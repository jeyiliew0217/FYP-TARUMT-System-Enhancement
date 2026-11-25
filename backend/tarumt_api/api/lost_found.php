<?php
require_once __DIR__ . '/../config/db.php';

$method = $_SERVER['REQUEST_METHOD'];

if ($method === 'GET') {
    $item_type = isset($_GET['item_type']) ? $_GET['item_type'] : null;
    $category = isset($_GET['category']) ? $_GET['category'] : null;
    $user_id = isset($_GET['user_id']) ? $_GET['user_id'] : null;
    $item_id = isset($_GET['item_id']) ? $_GET['item_id'] : null;

    try {
        // Auto-close any 'Pending Claim' matches older than 1 hour (1h timeout auto-claim if user does not select Claimed or Not)
        try {
            $conn->query("
                UPDATE item_match_results m
                JOIN lost_found_items l ON m.lost_item_id = l.item_id
                JOIN lost_found_items f ON m.found_item_id = f.item_id
                SET m.match_status = 'Closed',
                    l.status = 'Closed',
                    f.status = 'Closed',
                    m.updated_at = NOW(),
                    l.updated_at = NOW(),
                    f.updated_at = NOW()
                WHERE m.match_status = 'Pending Claim'
                  AND m.updated_at <= DATE_SUB(NOW(), INTERVAL 1 HOUR)
            ");
        } catch (Exception $e) {
            // Ignore if columns still syncing
        }

        // Handle match retrieval (single match or list of matches scoped to user)
        if (isset($_GET['action']) && ($_GET['action'] === 'get_matches' || $_GET['action'] === 'get_match')) {
            $isSingle = ($_GET['action'] === 'get_match');
            $matchId = !empty($_GET['match_id']) ? $_GET['match_id'] : null;
            $itemId = !empty($_GET['item_id']) ? $_GET['item_id'] : null;
            $userId = !empty($_GET['user_id']) ? trim(str_replace('student_', '', $_GET['user_id'])) : null;

            $params = [];
            $whereClause = "";

            if ($matchId && $matchId !== 'M00000001') {
                if ($userId) {
                    $whereClause = "WHERE m.match_id = :match_id AND (LOWER(REPLACE(l.user_id, 'student_', '')) = LOWER(:uid) OR LOWER(REPLACE(f.user_id, 'student_', '')) = LOWER(:uid))";
                    $params['match_id'] = $matchId;
                    $params['uid'] = $userId;
                } else {
                    $whereClause = "WHERE m.match_id = :match_id";
                    $params['match_id'] = $matchId;
                }
            } elseif ($itemId) {
                // Check if user is author/founder of this item
                $chkStmt = $conn->prepare("SELECT user_id, item_type FROM lost_found_items WHERE item_id = :item_id");
                $chkStmt->execute(['item_id' => $itemId]);
                $itemRow = $chkStmt->fetch(PDO::FETCH_ASSOC);

                $cleanItemUser = strtolower(trim(str_replace('student_', '', $itemRow['user_id'] ?? '')));
                $isAuthor = ($itemRow && $userId && $cleanItemUser === strtolower($userId));

                if ($isAuthor) {
                    // Founder/Author: sees all current and previous matches for this item
                    $whereClause = "WHERE (m.found_item_id = :item_id OR m.lost_item_id = :item_id) AND m.match_status NOT IN ('Dismissed', 'Low Similarity')";
                    $params['item_id'] = $itemId;
                } elseif ($userId) {
                    // Claimant or other student: ONLY see current and previous matches where they are a party!
                    $whereClause = "WHERE ((m.found_item_id = :item_id AND LOWER(REPLACE(l.user_id, 'student_', '')) = LOWER(:uid)) OR (m.lost_item_id = :item_id AND LOWER(REPLACE(f.user_id, 'student_', '')) = LOWER(:uid))) AND m.match_status NOT IN ('Dismissed', 'Low Similarity')";
                    $params['item_id'] = $itemId;
                    $params['uid'] = $userId;
                } else {
                    // Privacy protection: non-authenticated / non-party cannot view matches
                    echo json_encode(["status" => "success", "data" => $isSingle ? null : []]);
                    exit();
                }
            } elseif ($userId) {
                // Fetch all match conversations for this user (for Text Icon / Match Conversations history, including Unmatched, Unlinked, Closed)
                $whereClause = "WHERE (LOWER(REPLACE(l.user_id, 'student_', '')) = LOWER(:uid) OR LOWER(REPLACE(f.user_id, 'student_', '')) = LOWER(:uid)) AND m.match_status NOT IN ('Dismissed', 'Low Similarity')";
                $params['uid'] = $userId;
            } else {
                echo json_encode(["status" => "success", "data" => $isSingle ? null : []]);
                exit();
            }

            $sql = "
                SELECT m.*, 
                       l.title as lost_title, l.category as lost_category, l.user_id as lost_user_id, l.status as lost_status, lu.name as lost_author, lu.email as lost_email,
                       f.title as found_title, f.category as found_category, f.user_id as found_user_id, f.status as found_status, fu.name as found_author, fu.email as found_email
                FROM item_match_results m
                INNER JOIN (
                    SELECT MAX(match_id) as max_match_id
                    FROM item_match_results
                    WHERE match_status NOT IN ('Dismissed', 'Low Similarity')
                    GROUP BY lost_item_id, found_item_id
                ) latest ON m.match_id = latest.max_match_id
                JOIN lost_found_items l ON m.lost_item_id = l.item_id
                JOIN lost_found_items f ON m.found_item_id = f.item_id
                LEFT JOIN users lu ON l.user_id = lu.user_id
                LEFT JOIN users fu ON f.user_id = fu.user_id
                $whereClause
                  AND LOWER(REPLACE(l.user_id, 'student_', '')) != LOWER(REPLACE(f.user_id, 'student_', ''))
                ORDER BY CASE 
                    WHEN m.match_status = 'Matched' THEN 1 
                    WHEN m.match_status = 'Pending Claim' THEN 2 
                    WHEN m.match_status = 'Potential' THEN 3 
                    WHEN m.match_status = 'Closed' THEN 4 
                    WHEN m.match_status = 'Unmatched' THEN 5
                    WHEN m.match_status = 'Unlinked' THEN 6
                    ELSE 7 
                END, m.updated_at DESC, m.created_at DESC
            ";

            if ($isSingle) {
                $sql .= " LIMIT 1";
                $stmt = $conn->prepare($sql);
                $stmt->execute($params);
                $match = $stmt->fetch(PDO::FETCH_ASSOC);
                echo json_encode(["status" => "success", "data" => $match ?: null]);
                exit();
            } else {
                $stmt = $conn->prepare($sql);
                $stmt->execute($params);
                $matches = $stmt->fetchAll(PDO::FETCH_ASSOC);
                echo json_encode(["status" => "success", "count" => count($matches), "data" => $matches]);
                exit();
            }
        }

        $sql = "SELECT l.*, 
                       COALESCE(u.email, l.user_id) as contact, 
                       COALESCE(u.email, '') as user_email, 
                       COALESCE(u.name, 'Student') as author_name,
                       COALESCE(u.role, '') as user_role,
                       m.match_id,
                       m.match_status,
                       m.similarity_score,
                       m.proof_image as match_proof_image,
                       m.updated_at as match_updated_at,
                       m.created_at as match_created_at
                FROM lost_found_items l 
                LEFT JOIN users u ON l.user_id = u.user_id 
                LEFT JOIN (
                    SELECT m1.*
                    FROM item_match_results m1
                    INNER JOIN (
                        SELECT MAX(match_id) as max_match_id
                        FROM item_match_results
                        WHERE match_status NOT IN ('Unmatched', 'Rejected', 'Dismissed')
                        GROUP BY lost_item_id, found_item_id
                    ) m2 ON m1.match_id = m2.max_match_id
                ) m ON (
                    (l.item_id = m.lost_item_id OR l.item_id = m.found_item_id)
                    AND (l.matched_item_id = m.found_item_id OR l.matched_item_id = m.lost_item_id)
                )
                WHERE 1=1 AND l.status != 'Deleted'
                AND NOT (
                    (l.user_id LIKE 'A%' OR u.role LIKE '%Admin%')
                    AND (
                        (l.created_at IS NOT NULL AND l.created_at < DATE_SUB(NOW(), INTERVAL 30 DAY))
                        OR (l.created_at IS NULL AND STR_TO_DATE(l.date_reported, '%Y-%m-%d') < DATE_SUB(NOW(), INTERVAL 30 DAY))
                    )
                )";
        $params = [];

        if ($item_type && strtolower($item_type) !== 'all') {
            $sql .= " AND LOWER(l.item_type) = LOWER(:item_type)";
            $params['item_type'] = $item_type;
        }

        if ($category && $category !== 'All' && $category !== 'For You') {
            $sql .= " AND l.category = :category";
            $params['category'] = $category;
        }

        if ($user_id) {
            $sql .= " AND l.user_id = :user_id";
            $params['user_id'] = $user_id;
        }

        if ($item_id) {
            $sql .= " AND l.item_id = :item_id";
            $params['item_id'] = $item_id;
        }

        $sql .= " ORDER BY l.created_at DESC";

        $stmt = $conn->prepare($sql);
        $stmt->execute($params);
        $items = $stmt->fetchAll();

        // Attach images from lost_found_images table to each item
        $itemIds = array_column($items, 'item_id');
        $imagesByItem = [];

        if (!empty($itemIds)) {
            $inClause = implode(',', array_fill(0, count($itemIds), '?'));
            $imgStmt = $conn->prepare("SELECT item_id, image_url FROM lost_found_images WHERE item_id IN ($inClause) ORDER BY created_at ASC");
            $imgStmt->execute($itemIds);
            while ($row = $imgStmt->fetch()) {
                $imagesByItem[$row['item_id']][] = $row['image_url'];
            }
        }

        foreach ($items as &$item) {
            $imgs = $imagesByItem[$item['item_id']] ?? [];
            $item['images'] = $imgs;
            $item['image_url'] = !empty($imgs) ? $imgs[0] : null;
        }
        unset($item);

        echo json_encode([
            "status" => "success",
            "count" => count($items),
            "data" => $items
        ]);
    } catch (PDOException $e) {
        http_response_code(500);
        echo json_encode(["status" => "error", "message" => $e->getMessage()]);
    }
} elseif ($method === 'POST') {
    $input = json_decode(file_get_contents('php://input'), true);

    // 1. Handle Status Update or Match Linking
    if (isset($input['action']) && $input['action'] === 'update_status') {
        $itemId = $input['item_id'] ?? null;
        $newStatus = $input['status'] ?? 'Pending';
        $matchedId = $input['matched_item_id'] ?? null;
        $otherItemId = $input['other_item_id'] ?? null;
        $otherStatus = $input['other_status'] ?? null;
        $similarity = isset($input['similarity_score']) ? floatval($input['similarity_score']) : null;

        if (!$itemId) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Item ID is required."]);
            exit();
        }

        // Self-match prevention: disallow matching items owned by the same user
        if ($matchedId || $otherItemId) {
            $linkedId = $matchedId ?: $otherItemId;
            $chkUserStmt = $conn->prepare("SELECT item_id, user_id FROM lost_found_items WHERE item_id IN (:id1, :id2)");
            $chkUserStmt->execute(['id1' => $itemId, 'id2' => $linkedId]);
            $rows = $chkUserStmt->fetchAll(PDO::FETCH_ASSOC);
            if (count($rows) >= 2) {
                $u1 = strtolower(trim($rows[0]['user_id'] ?? ''));
                $u2 = strtolower(trim($rows[1]['user_id'] ?? ''));
                if (!empty($u1) && $u1 === $u2) {
                    http_response_code(400);
                    echo json_encode(["status" => "error", "message" => "You cannot match or connect your own post with yourself."]);
                    exit();
                }
            }
        }

        // Prevent connecting if item is already Matched or beyond
        if ($matchedId || $otherItemId) {
            $targetOpposingId = $otherItemId ?: $matchedId;
            $chkStatus = $conn->prepare("SELECT status FROM lost_found_items WHERE item_id = :id");
            $chkStatus->execute(['id' => $targetOpposingId]);
            $targetStatus = strtolower(trim($chkStatus->fetchColumn() ?: ''));
            if (in_array($targetStatus, ['matched', 'pending claim', 'pending_claim', 'closed', 'claimed', 'returned'])) {
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "This item has already been matched or claimed with another owner."]);
                exit();
            }
        }

        try {
            $stmt = $conn->prepare("UPDATE lost_found_items SET status = :status, matched_item_id = :matched_id, updated_at = NOW() WHERE item_id = :item_id");
            $stmt->execute([
                'status' => $newStatus,
                'matched_id' => $matchedId,
                'item_id' => $itemId
            ]);

            // If an opposing matched item was also linked
            if ($otherItemId && $otherStatus) {
                $stmtOther = $conn->prepare("UPDATE lost_found_items SET status = :status, matched_item_id = COALESCE(:matched_id, matched_item_id), updated_at = NOW() WHERE item_id = :item_id");
                $stmtOther->execute([
                    'status' => $otherStatus,
                    'matched_id' => $itemId,
                    'item_id' => $otherItemId
                ]);
            }

            // Record into item_match_results table if match is created
            $matchId = null;
            if ($matchedId || $otherItemId) {
                $linkedId = $matchedId ?: $otherItemId;
                // Determine which is Lost and which is Found
                $typeStmt = $conn->prepare("SELECT item_id, item_type FROM lost_found_items WHERE item_id IN (:id1, :id2)");
                $typeStmt->execute(['id1' => $itemId, 'id2' => $linkedId]);
                $types = $typeStmt->fetchAll(PDO::FETCH_KEY_PAIR);

                $lostId = ($types[$itemId] ?? '') === 'Lost' ? $itemId : $linkedId;
                $foundId = ($types[$itemId] ?? '') === 'Found' ? $itemId : $linkedId;

                if ($lostId && $foundId) {
                    // Check if match already exists between this pair
                    $chkExisting = $conn->prepare("SELECT match_id FROM item_match_results WHERE lost_item_id = :l AND found_item_id = :f LIMIT 1");
                    $chkExisting->execute(['l' => $lostId, 'f' => $foundId]);
                    $existingMatchId = $chkExisting->fetchColumn();

                    if ($existingMatchId) {
                        $matchId = $existingMatchId;
                        $conn->prepare("UPDATE item_match_results SET match_status = 'Potential', similarity_score = :score, updated_at = NOW() WHERE match_id = :m")
                            ->execute(['score' => $similarity !== null ? $similarity : 0.95, 'm' => $matchId]);
                    } else {
                        // Generate sequential match_id M0000000X
                        $stmtM = $conn->query("SELECT match_id FROM item_match_results WHERE match_id REGEXP '^M[0-9]+$' ORDER BY match_id DESC LIMIT 1");
                        $lastM = $stmtM->fetchColumn();
                        $nextM = 1;
                        if ($lastM && preg_match('/^M(\d+)$/', $lastM, $mm)) {
                            $nextM = intval($mm[1]) + 1;
                        }
                        $matchId = 'M' . str_pad($nextM, 8, '0', STR_PAD_LEFT);

                        $matchIns = $conn->prepare("INSERT INTO item_match_results (match_id, lost_item_id, found_item_id, similarity_score, match_status, created_at) 
                            VALUES (:match_id, :lost_id, :found_id, :score, 'Potential', NOW())");
                        $matchIns->execute([
                            'match_id' => $matchId,
                            'lost_id' => $lostId,
                            'found_id' => $foundId,
                            'score' => $similarity !== null ? $similarity : 0.95
                        ]);
                    }
                }
            }

            echo json_encode([
                "status" => "success",
                "message" => "Item status updated successfully",
                "item_id" => $itemId,
                "new_status" => $newStatus,
                "match_id" => $matchId ?? null
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 2. Action: Unmatch / Disconnect False Match
    if (isset($input['action']) && $input['action'] === 'unmatch') {
        $matchId = $input['match_id'] ?? null;
        $itemId = $input['item_id'] ?? null;

        try {
            $stmtFind = $conn->prepare("SELECT * FROM item_match_results WHERE match_id = :m OR lost_item_id = :i OR found_item_id = :i ORDER BY created_at DESC LIMIT 1");
            $stmtFind->execute(['m' => $matchId, 'i' => $itemId]);
            $match = $stmtFind->fetch();

            $lostId = null;
            $foundId = null;
            $foundNewStatus = 'Pending';
            $foundNewMatchedId = null;

            if ($match) {
                $lostId = $match['lost_item_id'];
                $foundId = $match['found_item_id'];

                $conn->prepare("UPDATE item_match_results SET match_status = 'Unmatched', updated_at = NOW() WHERE match_id = :m")
                    ->execute(['m' => $match['match_id']]);

                // Revert lost item to Pending
                $conn->prepare("UPDATE lost_found_items SET matched_item_id = NULL, status = 'Pending', updated_at = NOW() WHERE item_id = :l")
                    ->execute(['l' => $lostId]);

                // For found item, check if there are other potential matches left!
                $stmtOtherPot = $conn->prepare("SELECT lost_item_id FROM item_match_results WHERE found_item_id = :f AND match_id != :m AND match_status IN ('Potential', 'Potential Match') LIMIT 1");
                $stmtOtherPot->execute(['f' => $foundId, 'm' => $match['match_id']]);
                $otherPotLostId = $stmtOtherPot->fetchColumn();

                if ($otherPotLostId) {
                    $foundNewStatus = 'Potential Match';
                    $foundNewMatchedId = $otherPotLostId;
                    $conn->prepare("UPDATE lost_found_items SET matched_item_id = :other, status = 'Potential Match', updated_at = NOW() WHERE item_id = :f")
                        ->execute(['other' => $otherPotLostId, 'f' => $foundId]);
                } else {
                    $conn->prepare("UPDATE lost_found_items SET matched_item_id = NULL, status = 'Pending', updated_at = NOW() WHERE item_id = :f")
                        ->execute(['f' => $foundId]);
                }
            } else if ($itemId) {
                $conn->prepare("UPDATE lost_found_items SET matched_item_id = NULL, status = 'Pending', updated_at = NOW() WHERE item_id = :i OR matched_item_id = :i")
                    ->execute(['i' => $itemId]);
            }

            echo json_encode([
                "status" => "success",
                "message" => "Unmatched successfully. Both items returned to pending directory.",
                "lost_item_id" => $lostId,
                "found_item_id" => $foundId,
                "found_new_status" => $foundNewStatus,
                "found_new_matched_id" => $foundNewMatchedId
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 3. Action: Confirm Owner (Found Party confirms genuine lost owner)
    if (isset($input['action']) && $input['action'] === 'confirm_owner') {
        $matchId = $input['match_id'] ?? null;
        $finderId = $input['finder_id'] ?? null;

        try {
            $stmtFind = $conn->prepare("SELECT * FROM item_match_results WHERE match_id = :m LIMIT 1");
            $stmtFind->execute(['m' => $matchId]);
            $match = $stmtFind->fetch();

            if (!$match) {
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Match record not found"]);
                exit();
            }

            // Set this match to Matched
            $conn->prepare("UPDATE item_match_results SET match_status = 'Matched', updated_at = NOW() WHERE match_id = :m")
                ->execute(['m' => $matchId]);

            // Set both items to Matched, and link them to each other
            $conn->prepare("UPDATE lost_found_items SET status = 'Matched', matched_item_id = :other, updated_at = NOW() WHERE item_id = :this")
                ->execute(['other' => $match['found_item_id'], 'this' => $match['lost_item_id']]);
            $conn->prepare("UPDATE lost_found_items SET status = 'Matched', matched_item_id = :other, updated_at = NOW() WHERE item_id = :this")
                ->execute(['other' => $match['lost_item_id'], 'this' => $match['found_item_id']]);

            // Unlink all other competing matches on the same found item or lost item
            $stmtCompetitors = $conn->prepare("
                SELECT match_id, lost_item_id, found_item_id 
                FROM item_match_results 
                WHERE (found_item_id = :f OR lost_item_id = :l) 
                  AND match_id != :m 
                  AND match_status NOT IN ('Unmatched', 'Closed', 'Claimed', 'Unlinked')
            ");
            $stmtCompetitors->execute(['f' => $match['found_item_id'], 'l' => $match['lost_item_id'], 'm' => $matchId]);
            $competitors = $stmtCompetitors->fetchAll(PDO::FETCH_ASSOC);

            $unlinkedMatchIds = [];
            $unlinkedLostIds = [];
            foreach ($competitors as $comp) {
                $unlinkedMatchIds[] = $comp['match_id'];
                $conn->prepare("UPDATE item_match_results SET match_status = 'Unlinked', updated_at = NOW() WHERE match_id = :cm")
                    ->execute(['cm' => $comp['match_id']]);
                if ($comp['lost_item_id'] !== $match['lost_item_id']) {
                    $unlinkedLostIds[] = $comp['lost_item_id'];
                    $conn->prepare("UPDATE lost_found_items SET matched_item_id = NULL, status = 'Pending', updated_at = NOW() WHERE item_id = :li")
                        ->execute(['li' => $comp['lost_item_id']]);
                }
                if ($comp['found_item_id'] !== $match['found_item_id']) {
                    $conn->prepare("UPDATE lost_found_items SET matched_item_id = NULL, status = 'Pending', updated_at = NOW() WHERE item_id = :fi")
                        ->execute(['fi' => $comp['found_item_id']]);
                }
            }

            echo json_encode([
                "status" => "success", 
                "message" => "Owner confirmed. Item marked as Matched.",
                "confirmed_match_id" => $matchId,
                "lost_item_id" => $match['lost_item_id'],
                "found_item_id" => $match['found_item_id'],
                "unlinked_matches" => $unlinkedMatchIds,
                "unlinked_lost_ids" => $unlinkedLostIds
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 4. Action: Handover Item / Owner Found with Required Proof Photo
    if (isset($input['action']) && $input['action'] === 'handover_item') {
        $matchId = $input['match_id'] ?? null;
        $finderId = $input['finder_id'] ?? null;
        $proofImage = $input['proof_image'] ?? null;

        // Handover proof photo is strictly required!
        if (empty($proofImage) || strlen(trim($proofImage)) < 20) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Handover proof photo is strictly required."]);
            exit();
        }

        try {
            $stmtFind = $conn->prepare("SELECT * FROM item_match_results WHERE match_id = :m LIMIT 1");
            $stmtFind->execute(['m' => $matchId]);
            $match = $stmtFind->fetch();

            if (!$match) {
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Match record not found"]);
                exit();
            }

            // Update match with proof_image and Pending Claim
            $conn->prepare("UPDATE item_match_results SET match_status = 'Pending Claim', proof_image = :img, updated_at = NOW() WHERE match_id = :m")
                ->execute(['img' => $proofImage, 'm' => $matchId]);

            // Update both items to Pending Claim and link them directly to each other
            $conn->prepare("UPDATE lost_found_items SET status = 'Pending Claim', matched_item_id = :other, updated_at = NOW() WHERE item_id = :this")
                ->execute(['other' => $match['found_item_id'], 'this' => $match['lost_item_id']]);
            $conn->prepare("UPDATE lost_found_items SET status = 'Pending Claim', matched_item_id = :other, updated_at = NOW() WHERE item_id = :this")
                ->execute(['other' => $match['lost_item_id'], 'this' => $match['found_item_id']]);

            // Unlink all other competing matches connected to this found item or lost item, returning competing lost posts to Pending
            $stmtCompetitors = $conn->prepare("
                SELECT match_id, lost_item_id, found_item_id 
                FROM item_match_results 
                WHERE (found_item_id = :f OR lost_item_id = :l) 
                  AND match_id != :m 
                  AND match_status NOT IN ('Unmatched', 'Closed', 'Claimed', 'Unlinked')
            ");
            $stmtCompetitors->execute(['f' => $match['found_item_id'], 'l' => $match['lost_item_id'], 'm' => $matchId]);
            $competitors = $stmtCompetitors->fetchAll(PDO::FETCH_ASSOC);

            $unlinkedMatchIds = [];
            $unlinkedLostIds = [];
            foreach ($competitors as $comp) {
                $unlinkedMatchIds[] = $comp['match_id'];
                $conn->prepare("UPDATE item_match_results SET match_status = 'Unlinked', updated_at = NOW() WHERE match_id = :cm")
                    ->execute(['cm' => $comp['match_id']]);
                if ($comp['lost_item_id'] !== $match['lost_item_id']) {
                    $unlinkedLostIds[] = $comp['lost_item_id'];
                    $conn->prepare("UPDATE lost_found_items SET matched_item_id = NULL, status = 'Pending', updated_at = NOW() WHERE item_id = :li")
                        ->execute(['li' => $comp['lost_item_id']]);
                }
                if ($comp['found_item_id'] !== $match['found_item_id']) {
                    $conn->prepare("UPDATE lost_found_items SET matched_item_id = NULL, status = 'Pending', updated_at = NOW() WHERE item_id = :fi")
                        ->execute(['fi' => $comp['found_item_id']]);
                }
            }

            echo json_encode([
                "status" => "success",
                "message" => "Handover proof submitted. Status set to Pending Claim.",
                "lost_item_id" => $match['lost_item_id'],
                "found_item_id" => $match['found_item_id'],
                "unlinked_matches" => $unlinkedMatchIds,
                "unlinked_lost_ids" => $unlinkedLostIds
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 5. Action: Confirm Claim (Lost Party selects Claimed -> Both Lost and Found posts Closed)
    if (isset($input['action']) && $input['action'] === 'confirm_claim') {
        $matchId = $input['match_id'] ?? null;
        $ownerId = $input['owner_id'] ?? null;

        try {
            $stmtFind = $conn->prepare("SELECT * FROM item_match_results WHERE match_id = :m LIMIT 1");
            $stmtFind->execute(['m' => $matchId]);
            $match = $stmtFind->fetch();

            if (!$match) {
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Match record not found"]);
                exit();
            }

            // Update match to Closed
            $conn->prepare("UPDATE item_match_results SET match_status = 'Closed', updated_at = NOW() WHERE match_id = :m")
                ->execute(['m' => $matchId]);

            // Update both items to Closed
            $conn->prepare("UPDATE lost_found_items SET status = 'Closed', updated_at = NOW() WHERE item_id IN (:l, :f)")
                ->execute(['l' => $match['lost_item_id'], 'f' => $match['found_item_id']]);

            echo json_encode([
                "status" => "success",
                "message" => "Item claimed successfully! Case is now Closed.",
                "lost_item_id" => $match['lost_item_id'],
                "found_item_id" => $match['found_item_id']
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 6. Action: Not Claimed / Dispute Claim (Lost Party selects Not Claimed -> returns to active match so chat & proof upload remain open)
    if (isset($input['action']) && ($input['action'] === 'dispute_claim' || $input['action'] === 'not_claimed')) {
        $matchId = $input['match_id'] ?? null;
        $ownerId = $input['owner_id'] ?? null;

        try {
            $stmtFind = $conn->prepare("SELECT * FROM item_match_results WHERE match_id = :m LIMIT 1");
            $stmtFind->execute(['m' => $matchId]);
            $match = $stmtFind->fetch();

            if ($match) {
                $conn->prepare("UPDATE item_match_results SET match_status = 'Matched', proof_image = NULL, updated_at = NOW() WHERE match_id = :m")
                    ->execute(['m' => $matchId]);

                $conn->prepare("UPDATE lost_found_items SET status = 'Matched', updated_at = NOW() WHERE item_id IN (:l, :f)")
                    ->execute(['l' => $match['lost_item_id'], 'f' => $match['found_item_id']]);
            }

            echo json_encode([
                "status" => "success",
                "message" => "Marked as Not Claimed yet. Chat remains active for coordination.",
                "lost_item_id" => $match ? $match['lost_item_id'] : null,
                "found_item_id" => $match ? $match['found_item_id'] : null
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 7. Action: Soft Delete Item (Only the logged-in publisher of the post can delete it)
    if (isset($input['action']) && $input['action'] === 'delete_item') {
        $itemId = $input['item_id'] ?? null;
        $userId = $input['user_id'] ?? null;

        if (!$itemId) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Item ID is required for deletion."]);
            exit();
        }

        try {
            // Check ownership and current status
            $statusStmt = $conn->prepare("SELECT user_id, status, matched_item_id FROM lost_found_items WHERE item_id = :item_id");
            $statusStmt->execute(['item_id' => $itemId]);
            $itemRow = $statusStmt->fetch(PDO::FETCH_ASSOC);

            if (!$itemRow) {
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Item not found."]);
                exit();
            }

            $cleanItemOwner = strtolower(trim(str_replace('student_', '', $itemRow['user_id'] ?? '')));
            $cleanReqUser = strtolower(trim(str_replace('student_', '', $userId ?? '')));
            if (empty($cleanReqUser) || $cleanItemOwner !== $cleanReqUser) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Permission denied. You can only delete your own post."]);
                exit();
            }

            $currentStatus = strtolower(trim($itemRow['status'] ?? ''));
            if (in_array($currentStatus, ['matched', 'pending claim', 'pending_claim', 'closed', 'claimed', 'returned'])) {
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "Cannot delete post with an active or completed match ($currentStatus)."]);
                exit();
            }

            $otherId = $itemRow['matched_item_id'] ?? null;

            // Mark this item as Deleted (soft delete)
            $conn->prepare("UPDATE lost_found_items SET status = 'Deleted', matched_item_id = NULL, updated_at = NOW() WHERE item_id = :item_id")
                ->execute(['item_id' => $itemId]);

            // If matched, revert opposing item to Pending
            if ($otherId) {
                $conn->prepare("UPDATE lost_found_items SET matched_item_id = NULL, status = 'Pending', updated_at = NOW() WHERE item_id = :other_id")
                    ->execute(['other_id' => $otherId]);
                $conn->prepare("UPDATE item_match_results SET match_status = 'Unmatched', updated_at = NOW() WHERE lost_item_id = :item_id OR found_item_id = :item_id")
                    ->execute(['item_id' => $itemId]);
            }

            echo json_encode(["status" => "success", "message" => "Item successfully soft deleted."]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 2. Handle Item Creation
    if (!$input || empty($input['title']) || empty($input['item_type']) || empty($input['user_id'])) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Missing required fields (user_id, title, item_type)"]);
        exit();
    }

    try {
        // Generate formatted sequential item_id LF000000XX matching database schema
        $stmtId = $conn->query("SELECT item_id FROM lost_found_items WHERE item_id REGEXP '^LF[0-9]+$' ORDER BY item_id DESC LIMIT 1");
        $lastId = $stmtId->fetchColumn();
        if ($lastId && preg_match('/^LF(\d+)$/', $lastId, $m)) {
            $nextNum = intval($m[1]) + 1;
            $itemId = 'LF' . str_pad($nextNum, 8, '0', STR_PAD_LEFT);
        } else {
            $itemId = !empty($input['item_id']) && preg_match('/^LF\d+$/', $input['item_id']) ? $input['item_id'] : 'LF00000012';
        }

        // Standardize item_type to title-case 'Lost' or 'Found'
        $itemType = ucfirst(strtolower(trim($input['item_type'])));

        // Resolve user_id dynamically from users table (supports user_id, email, or username)
        $rawLfUserId = trim($input['user_id'] ?? '');
        $uStmt = $conn->prepare("SELECT user_id FROM users WHERE user_id = :uid OR email = :email OR email LIKE :email_prefix OR firebase_uid = :fuid LIMIT 1");
        $uStmt->execute([
            'uid' => $rawLfUserId,
            'email' => $rawLfUserId,
            'email_prefix' => $rawLfUserId . '@%',
            'fuid' => $rawLfUserId
        ]);
        $foundLfUid = $uStmt->fetchColumn();
        $cleanLfUserId = $foundLfUid ?: $rawLfUserId;

        $stmt = $conn->prepare("INSERT INTO lost_found_items 
            (item_id, user_id, item_type, title, category, description, location, date_reported, status, matched_item_id, created_at, updated_at) 
            VALUES (:item_id, :user_id, :item_type, :title, :category, :description, :location, :date_reported, :status, :matched_item_id, NOW(), NOW())");

        $stmt->execute([
            'item_id' => $itemId,
            'user_id' => $cleanLfUserId,
            'item_type' => $itemType,
            'title' => trim($input['title']),
            'category' => trim($input['category'] ?? 'Others'),
            'description' => trim($input['description'] ?? ''),
            'location' => trim($input['location'] ?? ''),
            'date_reported' => $input['date_reported'] ?? date('Y-m-d'),
            'status' => $input['status'] ?? 'Pending',
            'matched_item_id' => $input['matched_item_id'] ?? null
        ]);

        // Save image(s) into lost_found_images table
        $images = [];
        if (!empty($input['images']) && is_array($input['images'])) {
            $images = $input['images'];
        } elseif (!empty($input['image_url'])) {
            $images = [$input['image_url']];
        }

        if (!empty($images)) {
            // Sequential image_id LFIMG000000XX matching standard schema
            $stmtImg = $conn->query("SELECT image_id FROM lost_found_images WHERE image_id REGEXP '^LFIMG[0-9]+$' ORDER BY image_id DESC LIMIT 1");
            $lastImg = $stmtImg->fetchColumn();
            $nextImgNum = 1;
            if ($lastImg && preg_match('/^LFIMG(\d+)$/', $lastImg, $im)) {
                $nextImgNum = intval($im[1]) + 1;
            }

            $imgStmt = $conn->prepare("INSERT INTO lost_found_images (image_id, item_id, image_url, created_at) VALUES (:image_id, :item_id, :image_url, NOW())");
            foreach ($images as $img) {
                if (!empty($img)) {
                    $imgId = 'LFIMG' . str_pad($nextImgNum++, 8, '0', STR_PAD_LEFT);
                    $imgStmt->execute([
                        'image_id' => $imgId,
                        'item_id' => $itemId,
                        'image_url' => $img
                    ]);
                }
            }
        }

        http_response_code(201);
        echo json_encode([
            "status" => "success",
            "message" => "Item reported successfully",
            "item_id" => $itemId,
            "images" => $images
        ]);
    } catch (PDOException $e) {
        http_response_code(500);
        echo json_encode(["status" => "error", "message" => $e->getMessage()]);
    }
}
?>
