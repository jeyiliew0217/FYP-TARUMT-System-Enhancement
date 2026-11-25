<?php
require_once __DIR__ . '/../config/db.php';

// ─── 0. FETCH EXISTING SCHEMA COLUMNS UNCONDITIONALLY ─────────────
$existingCols = [];
try {
    $colQuery = $conn->query("SHOW COLUMNS FROM replacement_class_requests");
    if ($colQuery) {
        while ($row = $colQuery->fetch(PDO::FETCH_ASSOC)) {
            $existingCols[] = strtolower($row['Field']);
        }
    }
} catch (Exception $e) {}

// ─── AUTO-MIGRATE SCHEMA ONLY WHEN EXPLICITLY REQUESTED ────────────────
if (isset($_GET['migrate'])) {
    try {
        if (!empty($existingCols)) {
            if (!in_array('class_type', $existingCols)) {
                $conn->exec("ALTER TABLE replacement_class_requests ADD COLUMN class_type VARCHAR(50) DEFAULT 'Lecture' AFTER course_name");
            }
            if (!in_array('reviewed_by', $existingCols)) {
                $conn->exec("ALTER TABLE replacement_class_requests ADD COLUMN reviewed_by VARCHAR(100) DEFAULT 'Unreviewed' AFTER status");
            }
            if (!in_array('supporting_document', $existingCols)) {
                $conn->exec("ALTER TABLE replacement_class_requests ADD COLUMN supporting_document VARCHAR(255) DEFAULT NULL AFTER remarks");
            }
            if (!in_array('pdf_document', $existingCols)) {
                $conn->exec("ALTER TABLE replacement_class_requests ADD COLUMN pdf_document VARCHAR(255) DEFAULT NULL AFTER supporting_document");
            }
            if (!in_array('document_url', $existingCols)) {
                $conn->exec("ALTER TABLE replacement_class_requests ADD COLUMN document_url VARCHAR(255) DEFAULT NULL AFTER pdf_document");
            }
            if (!in_array('document_data', $existingCols)) {
                $conn->exec("ALTER TABLE replacement_class_requests ADD COLUMN document_data LONGTEXT DEFAULT NULL AFTER document_url");
            }
            if (!in_array('created_at', $existingCols)) {
                $conn->exec("ALTER TABLE replacement_class_requests ADD COLUMN created_at DATETIME DEFAULT NULL AFTER document_data");
            }
            if (!in_array('updated_at', $existingCols)) {
                $conn->exec("ALTER TABLE replacement_class_requests ADD COLUMN updated_at DATETIME DEFAULT NULL AFTER created_at");
            }
        }
    } catch (Exception $e) {}
}

// Ensure uploads/documents folder exists
$uploadDir = __DIR__ . '/../uploads/documents/';
if (!is_dir($uploadDir)) {
    @mkdir($uploadDir, 0777, true);
}

$method = $_SERVER['REQUEST_METHOD'];

if ($method === 'PUT' || ($method === 'POST' && isset($_GET['action']) && ($_GET['action'] === 'cancel' || $_GET['action'] === 'update_status'))) {
    $input = json_decode(file_get_contents('php://input'), true);
    $request_id = $input['request_id'] ?? $_GET['request_id'] ?? null;
    $new_status = $input['status'] ?? 'Cancelled';

    if (!$request_id) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Missing request_id"]);
        exit();
    }

    try {
        $stmt = $conn->prepare("UPDATE replacement_class_requests SET status = :status, updated_at = NOW() WHERE request_id = :request_id");
        $stmt->execute([
            'status' => $new_status,
            'request_id' => $request_id
        ]);

        // Real-time sync to Firestore so students receive immediate real-time device notification
        try {
            $fStmt = $conn->prepare("SELECT * FROM replacement_class_requests WHERE request_id = :request_id");
            $fStmt->execute(['request_id' => $request_id]);
            $rRow = $fStmt->fetch(PDO::FETCH_ASSOC);
            if ($rRow) {
                $fKey = 'AIzaSyDijVj2Ulo8TcAhgIOYlGvOa8byxvA4dzM';
                $fProject = 'tarumt-fyp-firebase';
                $fUrl = "https://firestore.googleapis.com/v1/projects/$fProject/databases/(default)/documents/replacement_class_requests/{$request_id}?key=$fKey";
                $fields = [
                    'request_id' => ['stringValue' => (string)$rRow['request_id']],
                    'id' => ['stringValue' => (string)$rRow['request_id']],
                    'user_id' => ['stringValue' => (string)$rRow['user_id']],
                    'staff_user_id' => ['stringValue' => (string)$rRow['user_id']],
                    'staff_name' => ['stringValue' => (string)($rRow['staff_name'] ?? 'Faculty Lecturer')],
                    'slot_id' => ['stringValue' => (string)$rRow['slot_id']],
                    'course_code' => ['stringValue' => (string)$rRow['course_code']],
                    'course_name' => ['stringValue' => (string)$rRow['course_name']],
                    'class_type' => ['stringValue' => (string)$rRow['class_type']],
                    'original_date' => ['stringValue' => (string)$rRow['original_date']],
                    'original_time' => ['stringValue' => (string)$rRow['original_time']],
                    'replacement_date' => ['stringValue' => (string)$rRow['replacement_date']],
                    'replacement_time' => ['stringValue' => (string)$rRow['replacement_time']],
                    'venue' => ['stringValue' => (string)$rRow['venue']],
                    'reason' => ['stringValue' => (string)($rRow['reason'] ?? '')],
                    'status' => ['stringValue' => (string)$rRow['status']],
                    'updated_at' => ['stringValue' => date('Y-m-d\TH:i:s\Z')]
                ];
                $fCtx = stream_context_create([
                    'http' => [
                        'method' => 'PATCH',
                        'header' => "Content-Type: application/json\r\n",
                        'content' => json_encode(['fields' => $fields]),
                        'timeout' => 3
                    ]
                ]);
                @file_get_contents($fUrl, false, $fCtx);
            }
        } catch (Exception $ign) {}

        echo json_encode([
            "status" => "success",
            "message" => "Replacement request status updated to {$new_status}",
            "request_id" => $request_id,
            "new_status" => $new_status
        ]);
        exit();
    } catch (PDOException $e) {
        http_response_code(500);
        echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        exit();
    }
} elseif ($method === 'GET') {
    $user_id = isset($_GET['user_id']) ? $_GET['user_id'] : null;
    $slot_id = isset($_GET['slot_id']) ? $_GET['slot_id'] : null;
    $status = isset($_GET['status']) ? $_GET['status'] : null;
    $week = isset($_GET['week']) ? $_GET['week'] : null;

    try {
        $include_doc = !empty($_GET['request_id']) || (isset($_GET['include_doc']) && $_GET['include_doc'] == '1');
        $docField = $include_doc ? "rcr.document_data" : "'' AS document_data";
        $sql = "SELECT 
                    rcr.request_id, rcr.user_id, rcr.slot_id, rcr.week_number, rcr.staff_name,
                    rcr.course_code, rcr.course_name, rcr.class_type, rcr.original_date, rcr.original_time,
                    rcr.replacement_date, rcr.replacement_time, rcr.venue, rcr.reason, rcr.status,
                    rcr.reviewed_by, rcr.remarks, rcr.supporting_document, rcr.pdf_document, rcr.document_url,
                    $docField,
                    rcr.created_at, rcr.updated_at,
                    ts.day_of_week,
                    ts.class_group,
                    COALESCE(rcr.class_type, ts.type, 'Lecture') AS class_type
                FROM replacement_class_requests rcr
                LEFT JOIN timetable_slots ts ON rcr.slot_id = ts.slot_id
                WHERE 1=1";
        $params = [];

        $request_id_filter = isset($_GET['request_id']) ? $_GET['request_id'] : null;
        if ($request_id_filter) {
            $sql .= " AND rcr.request_id = :req_id_filter";
            $params['req_id_filter'] = $request_id_filter;
        }

        if ($user_id) {
            $sql .= " AND (
                rcr.user_id = :user_id 
                OR rcr.slot_id IN (SELECT ste.slot_id FROM student_timetable_enrolments ste WHERE ste.student_user_id = :user_id_enr)
                OR rcr.slot_id IN (SELECT ts1.slot_id FROM timetable_slots ts1 WHERE ts1.staff_user_id = :user_id_staff)
                OR (rcr.slot_id IS NULL AND rcr.course_code IN (
                    SELECT ts2.course_code 
                    FROM timetable_slots ts2 
                    JOIN student_timetable_enrolments ste2 ON ts2.slot_id = ste2.slot_id 
                    WHERE ste2.student_user_id = :user_id_enr2
                ))
            )";
            $params['user_id'] = $user_id;
            $params['user_id_enr'] = $user_id;
            $params['user_id_staff'] = $user_id;
            $params['user_id_enr2'] = $user_id;
        }

        if ($slot_id) {
            $sql .= " AND rcr.slot_id = :slot_id";
            $params['slot_id'] = $slot_id;
        }

        if ($status) {
            $sql .= " AND rcr.status = :status";
            $params['status'] = $status;
        }

        if ($week) {
            $sql .= " AND rcr.week_number = :week";
            $params['week'] = $week;
        }

        $sql .= " ORDER BY COALESCE(rcr.updated_at, rcr.created_at) DESC, rcr.request_id DESC";

        $stmt = $conn->prepare($sql);
        $stmt->execute($params);
        $requests = $stmt->fetchAll();

        echo json_encode([
            "status" => "success",
            "count" => count($requests),
            "data" => $requests
        ]);
    } catch (Throwable $e) {
        http_response_code(500);
        echo json_encode(["status" => "error", "message" => $e->getMessage()]);
    }
} elseif ($method === 'POST') {
    $input = json_decode(file_get_contents('php://input'), true);

    if (!$input || empty($input['user_id']) || empty($input['course_code']) || empty($input['replacement_date'])) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Missing required fields (user_id, course_code, replacement_date)"]);
        exit();
    }

    try {
        // Check if staff already has another class scheduled on the proposed replacement date & time
        $rep_date = $input['replacement_date'] ?? '';
        $rep_time = $input['replacement_time'] ?? '14:00 - 16:00';
        $user_id = $input['user_id'];

        if (!empty($rep_date) && !empty($rep_time)) {
            $timestamp = strtotime($rep_date);
            if ($timestamp !== false) {
                $day_of_week = date('l', $timestamp);

                if (preg_match('/(\d{1,2})[:.](\d{2})\s*-\s*(\d{1,2})[:.](\d{2})/', $rep_time, $mReq)) {
                    $req_start = (int)$mReq[1] * 60 + (int)$mReq[2];
                    $req_end = (int)$mReq[3] * 60 + (int)$mReq[4];

                    // 1. Check regular timetable slots on that day for this staff
                    $slot_stmt = $conn->prepare("SELECT slot_id, subject, time_slot, room, type, class_group FROM timetable_slots WHERE staff_user_id = :staff_id AND day_of_week = :day");
                    $slot_stmt->execute(['staff_id' => $user_id, 'day' => $day_of_week]);
                    $existing_slots = $slot_stmt->fetchAll();

                    foreach ($existing_slots as $es) {
                        if (preg_match('/(\d{1,2})[:.](\d{2})\s*-\s*(\d{1,2})[:.](\d{2})/', $es['time_slot'], $mEs)) {
                            $es_start = (int)$mEs[1] * 60 + (int)$mEs[2];
                            $es_end = (int)$mEs[3] * 60 + (int)$mEs[4];

                            if ($req_start < $es_end && $req_end > $es_start) {
                                http_response_code(409);
                                echo json_encode([
                                    "status" => "error",
                                    "message" => "Schedule clash: Staff already has another class '{$es['subject']}' ({$es['time_slot']}, Room: {$es['room']}) scheduled on {$day_of_week} ({$rep_date})."
                                ]);
                                exit();
                            }
                        }
                    }

                    // 2. Check other active replacement requests for this staff on this date
                    $rep_stmt = $conn->prepare("SELECT request_id, course_name, replacement_time, venue FROM replacement_class_requests WHERE user_id = :staff_id AND replacement_date = :rep_date AND status != 'Rejected'");
                    $rep_stmt->execute(['staff_id' => $user_id, 'rep_date' => $rep_date]);
                    $existing_reps = $rep_stmt->fetchAll();

                    foreach ($existing_reps as $er) {
                        if (preg_match('/(\d{1,2})[:.](\d{2})\s*-\s*(\d{1,2})[:.](\d{2})/', $er['replacement_time'], $mEr)) {
                            $er_start = (int)$mEr[1] * 60 + (int)$mEr[2];
                            $er_end = (int)$mEr[3] * 60 + (int)$mEr[4];

                            if ($req_start < $er_end && $req_end > $er_start) {
                                http_response_code(409);
                                echo json_encode([
                                    "status" => "error",
                                    "message" => "Schedule clash: Staff already has another replacement class '{$er['course_name']}' ({$er['replacement_time']} at {$er['venue']}) scheduled on {$rep_date}."
                                ]);
                                exit();
                            }
                        }
                    }
                }
            }
        }

        // Prevent duplicate applications: If original session already has a pending or approved replacement application, reject submission
        $slot_id = !empty($input['slot_id']) ? $input['slot_id'] : null;
        $week_num = isset($input['week_number']) ? (int)$input['week_number'] : null;
        $orig_date = $input['original_date'] ?? '';
        $orig_time = $input['original_time'] ?? '';
        $courseCode = trim($input['course_code'] ?? '');

        if (!empty($slot_id) && $week_num !== null) {
            $check_existing = $conn->prepare("SELECT request_id, status FROM replacement_class_requests WHERE slot_id = :slot_id AND week_number = :week_num AND status IN ('Pending', 'Pending Approval', 'Approved')");
            $check_existing->execute(['slot_id' => $slot_id, 'week_num' => $week_num]);
            $existing_req = $check_existing->fetch(PDO::FETCH_ASSOC);
            if ($existing_req) {
                http_response_code(409);
                if (strcasecmp($existing_req['status'], 'Approved') === 0) {
                    echo json_encode([
                        "status" => "error",
                        "message" => "This class session (Week {$week_num}) has already been approved for replacement ({$existing_req['request_id']}). Duplicate replacement applications for an approved class session are not allowed."
                    ]);
                } else {
                    echo json_encode([
                        "status" => "error",
                        "message" => "This class session (Week {$week_num}) already has a pending replacement application ({$existing_req['request_id']}). You cannot submit another application until the pending request is resolved or cancelled."
                    ]);
                }
                exit();
            }
        } elseif (!empty($courseCode) && !empty($orig_date) && !empty($orig_time)) {
            $check_existing = $conn->prepare("SELECT request_id, status FROM replacement_class_requests WHERE course_code = :course_code AND original_date = :orig_date AND original_time = :orig_time AND status IN ('Pending', 'Pending Approval', 'Approved')");
            $check_existing->execute([
                'course_code' => $courseCode,
                'orig_date' => $orig_date,
                'orig_time' => $orig_time,
            ]);
            $existing_req = $check_existing->fetch(PDO::FETCH_ASSOC);
            if ($existing_req) {
                http_response_code(409);
                if (strcasecmp($existing_req['status'], 'Approved') === 0) {
                    echo json_encode([
                        "status" => "error",
                        "message" => "This class session has already been approved for replacement ({$existing_req['request_id']}). Duplicate replacement applications for an approved class session are not allowed."
                    ]);
                } else {
                    echo json_encode([
                        "status" => "error",
                        "message" => "This class session already has a pending replacement application ({$existing_req['request_id']}). You cannot submit another application until the pending request is resolved or cancelled."
                    ]);
                }
                exit();
            }
        }

        // Validate supporting document (required)
        $docFileName = $input['supporting_document'] ?? $input['file_name'] ?? null;
        $docBase64 = $input['document_data'] ?? null;

        if (empty($docFileName) || empty($docBase64)) {
            http_response_code(400);
            echo json_encode([
                "status" => "error",
                "message" => "Supporting document (image or PDF) is required."
            ]);
            exit();
        }

        // 1. Generate sequential request_id strictly formatted as 'REQ0000001'
        $maxStmt = $conn->query("SELECT MAX(CAST(SUBSTRING(request_id, 4) AS UNSIGNED)) AS max_id FROM replacement_class_requests WHERE request_id REGEXP '^REQ[0-9]{1,7}$'");
        $maxRow = $maxStmt ? $maxStmt->fetch(PDO::FETCH_ASSOC) : null;
        $maxNum = (!empty($maxRow) && isset($maxRow['max_id'])) ? (int)$maxRow['max_id'] : 0;
        $requestId = sprintf("REQ%07d", $maxNum + 1);

        $docFileName = $input['supporting_document'] ?? $input['file_name'] ?? null;
        $docBase64 = $input['document_data'] ?? null;
        $documentUrl = null;
        $status = $input['status'] ?? 'Pending';
        $reviewedBy = ($status === 'Pending') ? 'Unreviewed' : ($input['reviewed_by'] ?? 'Unreviewed');
        $adminRemarks = $input['remarks'] ?? null; // Remarks is reserved for admin remark

        // Ensure course_name does NOT include the course code
        $courseCode = trim($input['course_code'] ?? '');
        $rawCourseName = trim($input['course_name'] ?? '');
        if (!empty($courseCode) && stripos($rawCourseName, $courseCode) === 0) {
            $cleanCourseName = trim(substr($rawCourseName, strlen($courseCode)));
            $cleanCourseName = ltrim($cleanCourseName, " -:\t\n\r\0\x0B");
        } else {
            $cleanCourseName = $rawCourseName;
        }

        // Store PDF in dedicated pdf_document column
        $pdfDocument = null;
        if (!empty($input['pdf_document'])) {
            $pdfDocument = $input['pdf_document'];
        } elseif (!empty($docFileName) && strtolower(pathinfo($docFileName, PATHINFO_EXTENSION)) === 'pdf') {
            $pdfDocument = $docFileName;
        }

        // 2. Save uploaded file to server filesystem if file content provided
        if (!empty($docBase64) && !empty($docFileName)) {
            $uploadDir = __DIR__ . '/../uploads/documents/';
            if (!is_dir($uploadDir)) {
                @mkdir($uploadDir, 0777, true);
            }
            $safeFileName = preg_replace('/[^a-zA-Z0-9_\.-]/', '_', $docFileName);
            $savedFile = $requestId . '_' . $safeFileName;
            $destPath = $uploadDir . $savedFile;

            // Strip data: URI prefix if present
            $rawBase64 = $docBase64;
            if (strpos($rawBase64, ',') !== false) {
                $parts = explode(',', $rawBase64);
                $rawBase64 = end($parts);
            }
            $decoded = base64_decode($rawBase64);
            if ($decoded !== false) {
                @file_put_contents($destPath, $decoded);
                $documentUrl = 'uploads/documents/' . $savedFile;
            }
        }

        // Check columns present in schema
        $hasPdfCol = in_array('pdf_document', $existingCols);
        $hasDataCol = in_array('document_data', $existingCols);

        $cols = [
            'request_id', 'user_id', 'slot_id', 'week_number', 'staff_name',
            'course_code', 'course_name', 'original_date', 'original_time',
            'replacement_date', 'replacement_time', 'venue', 'reason',
            'status', 'reviewed_by', 'remarks', 'supporting_document'
        ];
        $vals = [
            ':request_id', ':user_id', ':slot_id', ':week_number', ':staff_name',
            ':course_code', ':course_name', ':original_date', ':original_time',
            ':replacement_date', ':replacement_time', ':venue', ':reason',
            ':status', ':reviewed_by', ':remarks', ':supporting_document'
        ];

        $rawRepUserId = trim($input['user_id'] ?? '');
        $uStmt = $conn->prepare("SELECT user_id FROM users WHERE user_id = :uid OR email = :email OR email LIKE :email_prefix OR firebase_uid = :fuid OR name = :name LIMIT 1");
        $uStmt->execute([
            'uid' => $rawRepUserId,
            'email' => $rawRepUserId,
            'email_prefix' => $rawRepUserId . '@%',
            'fuid' => $rawRepUserId,
            'name' => $input['staff_name'] ?? ''
        ]);
        $foundRepUid = $uStmt->fetchColumn();
        $cleanRepUserId = $foundRepUid ?: $rawRepUserId;

        $params = [
            'request_id' => $requestId,
            'user_id' => $cleanRepUserId,
            'slot_id' => $input['slot_id'] ?? null,
            'week_number' => isset($input['week_number']) ? (int)$input['week_number'] : 1,
            'staff_name' => $input['staff_name'] ?? 'Teaching Staff',
            'course_code' => $courseCode,
            'course_name' => $cleanCourseName,
            'original_date' => $input['original_date'] ?? date('Y-m-d'),
            'original_time' => $input['original_time'] ?? '08:00 - 10:00',
            'replacement_date' => $input['replacement_date'],
            'replacement_time' => $input['replacement_time'] ?? '14:00 - 16:00',
            'venue' => $input['venue'] ?? 'TBA',
            'reason' => $input['reason'] ?? '',
            'status' => $status,
            'reviewed_by' => $reviewedBy,
            'remarks' => $adminRemarks,
            'supporting_document' => $docFileName
        ];

        if ($hasPdfCol) {
            $cols[] = 'pdf_document';
            $vals[] = ':pdf_document';
            $params['pdf_document'] = $pdfDocument;
        }

        if (in_array('document_url', $existingCols)) {
            $cols[] = 'document_url';
            $vals[] = ':document_url';
            $params['document_url'] = $documentUrl;
        }

        if ($hasDataCol) {
            $cols[] = 'document_data';
            $vals[] = ':document_data';
            $params['document_data'] = $docBase64;
        }

        if (in_array('created_at', $existingCols)) {
            $cols[] = 'created_at';
            $vals[] = 'NOW()';
        }

        if (in_array('updated_at', $existingCols)) {
            $cols[] = 'updated_at';
            $vals[] = 'NOW()';
        }

        $colList = implode(', ', $cols);
        $valList = implode(', ', $vals);
        $stmt = $conn->prepare("INSERT INTO replacement_class_requests ($colList) VALUES ($valList)");
        $stmt->execute($params);

        http_response_code(201);
        echo json_encode([
            "status" => "success",
            "message" => "Replacement class request submitted successfully",
            "request_id" => $requestId
        ]);
    } catch (Throwable $e) {
        http_response_code(500);
        echo json_encode(["status" => "error", "message" => $e->getMessage()]);
    }
}
?>
