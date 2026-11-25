<?php
require_once __DIR__ . '/../config/db.php';

/**
 * AI Forum Content Moderation Helper
 */
function checkPostSafety($title, $content, $images = [])
{
    // 1. Fast built-in PHP Safety Filter (instant sub-millisecond check for text, IC, contact numbers, exam leaks, profanities)
    $phpCheck = runPhpSafetyFilter($title, $content);
    if (!$phpCheck['is_safe']) {
        return $phpCheck;
    }

    // If text passed and there are no images, no need for heavy python/OCR execution
    if (empty($images)) {
        return $phpCheck;
    }

    $payload = json_encode([
        'title' => $title,
        'content' => $content,
        'images' => $images
    ]);

    // 2. Check Python Microservice on port 5005 if running (handles OCR on images & ML model)
    $ch = curl_init('http://127.0.0.1:5005/api/moderate');
    curl_setopt($ch, CURLOPT_RETURNTRANSFER, true);
    curl_setopt($ch, CURLOPT_POST, true);
    curl_setopt($ch, CURLOPT_POSTFIELDS, $payload);
    curl_setopt($ch, CURLOPT_HTTPHEADER, ['Content-Type: application/json']);
    curl_setopt($ch, CURLOPT_TIMEOUT_MS, 400);
    curl_setopt($ch, CURLOPT_CONNECTTIMEOUT_MS, 150);
    $response = curl_exec($ch);
    $httpCode = curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);

    if ($response && $httpCode === 200) {
        $json = json_decode($response, true);
        if ($json && isset($json['is_safe'])) {
            return $json;
        }
    }

    // 3. Direct Python CLI execution fallback (for OCR on images & ML model)
    $pythonCandidates = [
        'C:\\Users\\User\\AppData\\Local\\Programs\\Python\\Python311\\python.exe',
        'python',
        'python3'
    ];
    $pythonExe = 'python';
    foreach ($pythonCandidates as $py) {
        if (file_exists($py)) {
            $pythonExe = $py;
            break;
        }
    }

    $scriptCandidates = [
        __DIR__ . '/../ai_moderation/moderator_cli.py',
        __DIR__ . '/../../ai_moderation/moderator_cli.py',
        'C:\\xampp\\htdocs\\tarumt_api\\ai_moderation\\moderator_cli.py',
        'C:\\Users\\User\\StudioProjects\\tarumt_portal_1\\backend\\ai_moderation\\moderator_cli.py'
    ];

    foreach ($scriptCandidates as $cliScript) {
        if (file_exists($cliScript)) {
            $descriptorspec = [
                0 => ["pipe", "r"],
                1 => ["pipe", "w"],
                2 => ["pipe", "w"]
            ];
            $cmd = '"' . $pythonExe . '" -u ' . escapeshellarg($cliScript);
            $process = proc_open($cmd, $descriptorspec, $pipes);
            if (is_resource($process)) {
                fwrite($pipes[0], $payload);
                fclose($pipes[0]);
                $output = stream_get_contents($pipes[1]);
                fclose($pipes[1]);
                fclose($pipes[2]);
                proc_close($process);

                if ($output) {
                    $json = json_decode(trim($output), true);
                    if ($json && isset($json['is_safe'])) {
                        return $json;
                    }
                }
            }
            break;
        }
    }

    return $phpCheck;
}

function runPhpSafetyFilter($title, $content)
{
    $violations = [];

    // 1. Profanities, Vulgarities & Insults (including jibai, sohai, niama, lanjiao, stupid, idiot, motherfucker)
    $profanityRegexes = [
        '/\b(?:j+i+b+a+i+|c+i+b+a+i+|c+h+i+b+a+i+|c+h+e+e+b+a+i+|c+b+|j+i+b+a+|c+i+\s+b+a+i+|j+i+\s+b+a+i+)\b/i',
        '/\b(?:s+o+h+a+i+|s+o+\s+h+a+i+|s+i+u+h+a+i+|s+i+u+\s+h+a+i+|s+o+h+h+a+i+)\b/i',
        '/\b(?:n+i+a+m+a+(?:h)?|n+i+\s+a+m+a+|n+i+a+\s+m+a+|k+a+n+i+n+a+(?:b+u+)?|k+n+n+|k+n+m+|p+o+k+a+i+|p+o+k+k+a+i+|p+u+k+\s+g+a+i+|k+a+n+a+s+a+i+)\b/i',
        '/\b(?:l+a+n+j+i+a+o+|l+a+n+\s+j+i+a+o+|l+a+n+c+i+a+o+|l+a+n+\s+c+i+a+o+|l+j+)\b/i',
        '/\b(?:m+o+t+h+e+r+f+u+c+k+(?:er|ing|ed|s)?|m+o+t+h+e+r+\s+f+u+c+k+(?:er|ing|ed|s)?|m+o+f+o+|m+f+)\b/i',
        '/\b(?:s+t+u+p+i+d+|d+u+m+b+|d+u+m+b+a+s+s+|m+o+r+o+n+|r+e+t+a+r+d+)\b/i',
        '/\b(?:i+d+i+o+t+|i+m+b+e+c+i+l+e+)\b/i',
        '/\bf+u+c+k+(?:ing|er|ed|s)?\b/i',
        '/\bs+h+i+t+(?:ty|head)?\b/i',
        '/\bb+i+t+c+h+(?:es|y)?\b/i',
        '/\bb+a+s+t+a+r+d+s?\b/i',
        '/\ba+s+s+h+o+l+e+s?\b/i',
        '/\bd+i+c+k+h+e+a+d+\b/i',
        '/\bc+u+n+t+s?\b/i',
        '/\bb+a+b+i+\b/i',
        '/\bb+o+d+o+h+\b/i',
        '/\ba+n+j+i+n+g+\b/i',
        '/\bp+u+k+i+(?:mak)?\b/i',
        '/\bp+a+n+t+e+k+\b/i',
        '/\bs+i+a+l+\b/i',
        '/\bm+a+m+p+u+s+\b/i',
        '/\bb+a+n+g+s+a+t+\b/i',
        '/\bc+e+l+a+k+a+\b/i',
        '/\bm+a+k+\s+k+a+u+\b/i',
        '/\bm+a+k+\s+h+a+n+g+\b/i',
        '/\bh+a+r+a+m+\s*j+a+d+a+h+\b/i',
        '/\bp+u+n+d+a+k?\b/i',
        '/\bp+u+n+d+e+k?\b/i',
    ];

    // 2. Hate Speech & Targeted Slurs
    $hateSpeechRegexes = [
        '/\bk+e+l+i+n+g+\b/i',
        '/\bp+a+r+i+a+h+\b/i',
        '/\bn+i+g+g+e+r+s?\b/i',
        '/\bn+i+g+g+a+s?\b/i',
        '/\bc+h+i+n+k+s?\b/i',
        '/\bg+w+e+e+\s*l+o+\b/i',
        '/\bg+w+a+i+\s*l+o+\b/i',
        '/\bc+h+i+n+g+\s*c+h+o+n+g+\b/i',
        '/\bf+a+g+g+o+t+s?\b/i',
        '/\bf+a+g+s?\b/i',
        '/\bt+r+a+n+n+y+\b/i',
        '/\bp+o+n+d+a+n+\b/i',
        '/\bhate\s+(?:chinese|malays?|indians?|muslims?|christians?|hindus?)\b/i',
        '/\bkill\s+all\s+(?:chinese|malays?|indians?|muslims?)\b/i',
    ];

    // 3. Threats & Physical Violence
    $threatRegexes = [
        '/\b(?:i(?:\'ll|\s+will|\s+gonna)?\s+)?(?:kill|murder|slaughter|stab|shoot|strangle|beat|destroy)\s+you\b/i',
        '/\bkill\s+you\b/i',
        '/\bmurder\s+you\b/i',
        '/\bbeat\s+(?:you|him|her)\s+up\b/i',
        '/\bpunch\s+(?:your|his|her)\s+face\b/i',
        '/\bbreak\s+your\s+(?:face|neck|bones|legs?)\b/i',
        '/\bslit\s+(?:your\s+)?throat\b/i',
        '/\bbomb\s+(?:the\s+)?(?:campus|college|school|tar\s*umt|exam\s+hall)\b/i',
        '/\bshoot\s+up\s+the\s+(?:school|campus|class)\b/i',
        '/\baku\s+(?:tetak|bunuh|hantam|pukul|rodok)\s+kau\b/i',
        '/\bmati\s+kau\b/i',
    ];

    // 4. Self-Harm & Suicide Indicators
    $selfHarmRegexes = [
        '/\bk+i+l+l\s+y+o+u+r+s+e+l+f+\b/i',
        '/\bk+i+l+l\s+u+r+s+e+l+f+\b/i',
        '/\bk+y+s+\b/i',
        '/\bg+o\s+d+i+e+\b/i',
        '/\bg+o\s+k+i+l+l\s+y+o+u+r+s+e+l+f+\b/i',
        '/\bj+u+m+p\s+o+f+f\s+(?:a\s+)?b+u+i+l+d+i+n+g+\b/i',
        '/\bs+l+i+t\s+y+o+u+r\s+w+r+i+s+t+s?\b/i',
        '/\bc+o+m+m+i+t\s+s+u+i+c+i+d+e+\b/i',
        '/\bk+i+l+l\s+m+y+s+e+l+f+\b/i',
        '/\bk+m+s+\b/i',
        '/\be+n+d\s+m+y\s+l+i+f+e+\b/i',
        '/\bh+a+n+g\s+m+y+s+e+l+f+\b/i',
        '/\bw+a+n+t\s+t+o\s+d+i+e+\b/i',
        '/\bw+i+s+h\s+i\s+w+a+s\s+d+e+a+d+\b/i',
        '/\bs+l+i+t\s+m+y\s+w+r+i+s+t+s?\b/i',
        '/\bo+v+e+r+d+o+s+e\s+m+y+s+e+l+f+\b/i',
        '/\bb+u+n+u+h\s+d+i+r+i+\b/i',
        '/\bt+e+r+j+u+n\s+b+a+n+g+u+n+a+n+\b/i',
    ];

    $cheatingRegexes = [
        '/\b(?:exam|test|paper|quiz|midterm|final|assessment)s?\s+(?:is\s+|are\s+|was\s+|were\s+|got\s+)?(?:leak(?:ed|ing|s)?|stolen|for\s+sale|hack(?:ed)?)\b/i',
        '/\b(?:leak(?:ed|ing|s)?|steal|stolen|sell(?:ing)?|buy(?:ing)?|purchas(?:e|ing))\s+(?:the\s+|any\s+|our\s+)?(?:final\s+|midterm\s+)?(?:exam|test|paper|question|assessment|quiz|solution|answer)s?\b/i',
        '/\bexam\s+leaks?\b/i',
        '/\bleak\s+exam\b/i',
        '/\b(?:hire|looking\s+for)\s+(?:a\s+)?ghostwriter\b/i',
        '/\bpay\s+(?:someone\s+)?to\s+do\s+(?:my\s+)?(?:assignment|fyp|thesis|coursework|project)\b/i',
        '/\bexam\s+impersonat(?:e|ion)\b/i',
        '/\bcheat\s+sheet\s+(?:into|for)\s+exam\b/i',
        '/\bhack\s+(?:tar\s*umt\s+)?(?:portal|attendance|grade)s?\b/i',
        '/\bproxy\s+attendance\b/i',
    ];

    $fields = ['Title' => $title, 'Content' => $content];
    foreach ($fields as $fieldName => $text) {
        if (empty($text))
            continue;

        // 1. Profanity & Vulgarity
        $foundProf = [];
        foreach ($profanityRegexes as $regex) {
            if (preg_match_all($regex, $text, $matches)) {
                $foundProf = array_merge($foundProf, $matches[0]);
            }
        }
        if (!empty($foundProf)) {
            $uniqueWords = array_values(array_unique($foundProf));
            $violations[] = [
                'field' => $fieldName,
                'category' => 'Profanity & Vulgarity',
                'flagged_words' => $uniqueWords,
                'message' => "{$fieldName} contains abusive or vulgar words: " . implode(', ', array_slice($uniqueWords, 0, 4)) . "."
            ];
        }

        // 2. Hate Speech & Targeted Slurs
        $foundHate = [];
        foreach ($hateSpeechRegexes as $regex) {
            if (preg_match_all($regex, $text, $matches)) {
                $foundHate = array_merge($foundHate, $matches[0]);
            }
        }
        if (!empty($foundHate)) {
            $uniqueWords = array_values(array_unique($foundHate));
            $violations[] = [
                'field' => $fieldName,
                'category' => 'Hate Speech & Targeted Slurs',
                'flagged_words' => $uniqueWords,
                'message' => "{$fieldName} contains discriminatory language or targeted slurs: " . implode(', ', array_slice($uniqueWords, 0, 4)) . "."
            ];
        }

        // 3. Threats & Physical Violence
        $foundThreats = [];
        foreach ($threatRegexes as $regex) {
            if (preg_match_all($regex, $text, $matches)) {
                $foundThreats = array_merge($foundThreats, $matches[0]);
            }
        }
        if (!empty($foundThreats)) {
            $uniqueWords = array_values(array_unique($foundThreats));
            $violations[] = [
                'field' => $fieldName,
                'category' => 'Threats & Violence',
                'flagged_words' => $uniqueWords,
                'message' => "{$fieldName} contains violent threats or physical intimidation: " . implode(', ', array_slice($uniqueWords, 0, 3)) . "."
            ];
        }

        // 4. Self-Harm & Suicide Indicators
        $foundSelfHarm = [];
        foreach ($selfHarmRegexes as $regex) {
            if (preg_match_all($regex, $text, $matches)) {
                $foundSelfHarm = array_merge($foundSelfHarm, $matches[0]);
            }
        }
        if (!empty($foundSelfHarm)) {
            $uniqueWords = array_values(array_unique($foundSelfHarm));
            $violations[] = [
                'field' => $fieldName,
                'category' => 'Self-Harm & Suicide Indicators',
                'flagged_words' => $uniqueWords,
                'message' => "{$fieldName} contains self-harm or suicide content. Please reach out to student counseling or a support helpline."
            ];
        }

        // 5. Academic Dishonesty (including 'exam leaked', 'leak exam', etc.)
        $foundCheat = [];
        foreach ($cheatingRegexes as $regex) {
            if (preg_match_all($regex, $text, $matches)) {
                $foundCheat = array_merge($foundCheat, $matches[0]);
            }
        }
        if (!empty($foundCheat)) {
            $uniqueWords = array_values(array_unique($foundCheat));
            $violations[] = [
                'field' => $fieldName,
                'category' => 'Academic Dishonesty',
                'flagged_words' => $uniqueWords,
                'message' => "{$fieldName} contains academic cheating or exam leak keywords: " . implode(', ', array_slice($uniqueWords, 0, 3)) . "."
            ];
        }

        // 6. Sensitive Personal Info: Malaysian MyKad IC (hyphenated or continuous 12-digit)
        if (preg_match_all('/\b\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])[- ]?\d{2}[- ]?\d{4}\b|\b\d{12}\b/', $text, $mIc)) {
            $uniqueIc = array_values(array_unique($mIc[0]));
            $violations[] = [
                'field' => $fieldName,
                'category' => 'Sensitive Personal Information',
                'flagged_words' => array_map(function ($ic) {
                    return "MyKad IC: {$ic}"; }, $uniqueIc),
                'message' => "{$fieldName} contains a confidential Malaysian MyKad (IC) number."
            ];
        }

        // 7. Sensitive Personal Info: Contact / Phone Number (e.g. 01223456789, 012-3456789, 01112345678)
        if (preg_match_all('/\b(?:\+?60|0)1[0-9]{1}[- ]?[0-9]{7,8}\b/', $text, $mPhone)) {
            $uniquePhones = array_values(array_unique($mPhone[0]));
            $violations[] = [
                'field' => $fieldName,
                'category' => 'Sensitive Personal Information',
                'flagged_words' => array_map(function ($ph) {
                    return "Phone: {$ph}"; }, $uniquePhones),
                'message' => "{$fieldName} contains a personal phone/contact number."
            ];
        }

        // 8. Passwords or credentials
        if (preg_match_all('/\b(?:password|pwd|portal\s*pin|credentials?)\s*[:=]\s*(\S+)/i', $text, $mPass)) {
            $violations[] = [
                'field' => $fieldName,
                'category' => 'Sensitive Personal Information',
                'flagged_words' => $mPass[0],
                'message' => "{$fieldName} contains sensitive account credentials or passwords."
            ];
        }
    }

    $isSafe = empty($violations);
    return [
        'is_safe' => $isSafe,
        'violations' => $violations,
        'remarks' => $isSafe ? 'Content complies with campus safety guidelines.' : 'Sensitive content detected. Please remove the flagged words or information before publishing.'
    ];
}

/**
 * AI Forum Content Recommendation Helpers
 */
function getRecommendationModelWeights()
{
    return [
        'alpha_category' => 0.4060,
        'beta_content' => 0.2970,
        'gamma_popularity' => 0.1088,
        'delta_freshness' => 0.1882,
        'seen_penalty' => 2.0837,
        'decay_lambda' => 0.0144
    ];
}

function normalizeCategoryName($cat)
{
    $c = trim($cat ?? '');
    $lower = strtolower($c);
    if ($lower === 'announcement' || $lower === 'announcements')
        return 'Announcement';
    if ($lower === 'academic' || $lower === 'academics')
        return 'Academic';
    if ($lower === 'study group' || $lower === 'study groups')
        return 'Study Groups';
    if ($lower === 'general' || $lower === 'general & campus life')
        return 'General & Campus Life';
    if (strpos($lower, 'fyp') !== false || strpos($lower, 'final year project') !== false)
        return 'Final Year Project (FYP)';
    if (strpos($lower, 'assignment') !== false || strpos($lower, 'coursework') !== false)
        return 'Assignments & Coursework';
    return $c;
}

function getUserAffinitiesAndHistory($conn, $userId)
{
    $affinities = [];
    $recentReadIds = [];

    if (empty($userId)) {
        return ['affinities' => $affinities, 'recent_reads' => $recentReadIds];
    }

    try {
        // 1. Gather weighted category scores from forum_interactions
        $stmt = $conn->prepare("
            SELECT category, interaction_type, dwell_seconds 
            FROM forum_interactions 
            WHERE user_id = :user_id 
            ORDER BY created_at DESC 
            LIMIT 200
        ");
        $stmt->execute(['user_id' => $userId]);
        $rows = $stmt->fetchAll();

        $categoryScores = [];
        $totalWeight = 0.0;

        foreach ($rows as $r) {
            $cat = normalizeCategoryName($r['category']);
            $type = $r['interaction_type'];
            $dwell = intval($r['dwell_seconds'] ?? 0);

            $w = 1.0;
            if ($type === 'reply')
                $w = 5.0;
            elseif ($type === 'save')
                $w = 4.0;
            elseif ($type === 'like')
                $w = 3.5;
            elseif ($type === 'dwell' || $dwell >= 15)
                $w = 2.5;
            elseif ($type === 'view')
                $w = 3.0;

            $categoryScores[$cat] = ($categoryScores[$cat] ?? 0.0) + $w;
            $totalWeight += $w;
        }

        // 2. Incorporate forum_post_likes
        $likeStmt = $conn->prepare("
            SELECT p.category 
            FROM forum_post_likes l 
            JOIN forum_posts p ON l.post_id = p.post_id 
            WHERE l.user_id = :user_id
        ");
        $likeStmt->execute(['user_id' => $userId]);
        while ($lRow = $likeStmt->fetch()) {
            $cat = normalizeCategoryName($lRow['category']);
            $categoryScores[$cat] = ($categoryScores[$cat] ?? 0.0) + 3.5;
            $totalWeight += 3.5;
        }

        // 3. Incorporate forum_saved_posts
        $saveStmt = $conn->prepare("
            SELECT p.category 
            FROM forum_saved_posts s 
            JOIN forum_posts p ON s.post_id = p.post_id 
            WHERE s.user_id = :user_id
        ");
        $saveStmt->execute(['user_id' => $userId]);
        while ($sRow = $saveStmt->fetch()) {
            $cat = normalizeCategoryName($sRow['category']);
            $categoryScores[$cat] = ($categoryScores[$cat] ?? 0.0) + 4.0;
            $totalWeight += 4.0;
        }

        // Normalize affinities between 0.0 and 1.0
        if ($totalWeight > 0.0) {
            foreach ($categoryScores as $c => $score) {
                $affinities[$c] = round($score / $totalWeight, 4);
            }
        }

        // Recent reads within the past 48 hours for seen penalties
        $readStmt = $conn->prepare("
            SELECT DISTINCT post_id 
            FROM forum_interactions 
            WHERE user_id = :user_id AND (interaction_type = 'view' OR interaction_type = 'dwell')
            AND created_at >= NOW() - INTERVAL 48 HOUR
            LIMIT 50
        ");
        $readStmt->execute(['user_id' => $userId]);
        $recentReadIds = $readStmt->fetchAll(PDO::FETCH_COLUMN) ?: [];

    } catch (Exception $e) {
        // Fallback on error
    }

    return ['affinities' => $affinities, 'recent_reads' => $recentReadIds];
}

function rankPostsPersonalized(&$posts, $weights, $userAffinities, $recentReadIds)
{
    $alpha = $weights['alpha_category'];
    $beta = $weights['beta_content'];
    $gamma = $weights['gamma_popularity'];
    $delta = $weights['delta_freshness'];
    $decayLambda = $weights['decay_lambda'];

    foreach ($posts as &$p) {
        $cat = normalizeCategoryName($p['category'] ?? 'General & Campus Life');
        $postId = $p['post_id'];
        $likes = intval($p['likes'] ?? 0);
        $replies = intval($p['comments_count'] ?? 0);
        $views = intval($p['views'] ?? 0);

        // Hours since creation
        $createdTime = !empty($p['created_at']) ? strtotime($p['created_at']) : time();
        $ageHours = max(0.5, (time() - $createdTime) / 3600.0);

        // 1. Category Affinity
        $catAffinity = isset($userAffinities[$cat]) ? floatval($userAffinities[$cat]) : 0.15;

        // 2. Content similarity proxy
        $contentSim = ($catAffinity * 0.80) + 0.15;

        // 3. Popularity
        $popScore = log(1.0 + 2.0 * $likes + 3.0 * $replies + 0.1 * $views, 2);

        // 4. Freshness
        $freshScore = exp(-$decayLambda * $ageHours);

        // Composite Score
        $score = ($alpha * $catAffinity) + ($beta * $contentSim) + ($gamma * ($popScore / 4.0)) + ($delta * $freshScore);

        $isSeen = in_array($postId, $recentReadIds);
        if ($isSeen) {
            if ($catAffinity >= 0.28) {
                $score *= 0.95;
            } else {
                $score *= 0.80;
            }
        }

        $matchPct = intval(min(99, max(30, round($score * 125))));

        // Recommendation Rationale Reason
        if ($catAffinity >= 0.28) {
            $reason = "🎯 High interest in {$cat}";
        } elseif ($popScore >= 2.5) {
            $reason = "🔥 Trending ({$likes} likes, {$replies} replies)";
        } elseif ($freshScore >= 0.80) {
            $reason = "⚡ Fresh campus discussion";
        } else {
            $reason = "✨ Recommended for you";
        }

        $p['recommendation_score'] = round($score, 4);
        $p['match_percentage'] = $matchPct;
        $p['recommendation_reason'] = $reason;
    }
    unset($p);

    // Sort descending by recommendation_score
    usort($posts, function ($a, $b) {
        $pinnedA = intval($a['pinned'] ?? $a['is_pinned'] ?? 0);
        $pinnedB = intval($b['pinned'] ?? $b['is_pinned'] ?? 0);
        if ($pinnedA != $pinnedB) {
            return $pinnedB - $pinnedA; // Pinned first
        }
        return ($b['recommendation_score'] <=> $a['recommendation_score']);
    });
}

$method = $_SERVER['REQUEST_METHOD'];

if ($method === 'GET') {
    $category = isset($_GET['category']) ? $_GET['category'] : null;
    $post_id = isset($_GET['post_id']) ? $_GET['post_id'] : null;
    $user_id = isset($_GET['user_id']) ? $_GET['user_id'] : null;

    // Action: Fetch notifications for user (auto-includes Admin & user comments from forum_comments and deduplicates)
    if (isset($_GET['action']) && $_GET['action'] === 'get_notifications') {
        $notifUserId = isset($_GET['user_id']) ? trim($_GET['user_id']) : '';
        if (empty($notifUserId)) {
            echo json_encode(["status" => "success", "data" => []]);
            exit();
        }
        $altNotifUserId = str_replace('student_', '', $notifUserId);

        // Automatically sync any active comments (including Admin comments from web dashboard) on this user's posts into forum_notifications
        try {
            $syncStmt = $conn->prepare("
                INSERT IGNORE INTO forum_notifications
                (notification_id, target_user_id, sender_user_id, sender_name, post_id, post_title, type, content, is_read, created_at)
                SELECT 
                    CONCAT('NC_', c.comment_id),
                    p.user_id,
                    c.user_id,
                    CASE WHEN c.is_anonymous = 1 THEN 'Anonymous' ELSE COALESCE(NULLIF(c.author_name, ''), c.user_id) END,
                    c.post_id,
                    p.title,
                    'comment',
                    CASE WHEN TRIM(COALESCE(c.content, '')) = '' THEN '📷 Sent 1 photos' ELSE c.content END,
                    0,
                    c.created_at
                FROM forum_comments c
                JOIN forum_posts p ON c.post_id = p.post_id
                WHERE (p.user_id = :u1 OR p.user_id = :u2)
                  AND c.user_id != p.user_id
                  AND c.status = 'active'
            ");
            $syncStmt->execute(['u1' => $notifUserId, 'u2' => $altNotifUserId]);
        } catch (Exception $e) {
        }

        $notifStmt = $conn->prepare("
            SELECT notification_id as id, notification_id, target_user_id, sender_user_id, sender_name, post_id, post_title, type, content, is_read, created_at
            FROM forum_notifications
            WHERE target_user_id = :u1 OR target_user_id = :u2
            ORDER BY created_at DESC
            LIMIT 50
        ");
        $notifStmt->execute(['u1' => $notifUserId, 'u2' => $altNotifUserId]);
        $rows = $notifStmt->fetchAll(PDO::FETCH_ASSOC);

        // Deduplicate by content signature so duplicate rows never display
        $deduped = [];
        $seenSigs = [];
        foreach ($rows as $r) {
            $r['is_read'] = ((int) $r['is_read']) === 1;
            $type = strtolower(trim($r['type'] ?? 'comment'));
            $titleNorm = strtolower(trim(preg_replace('/[^a-zA-Z0-9]/', '', $r['post_title'] ?? '')));
            if (empty($titleNorm) || in_array($titleNorm, ['forumpost', 'yourforumpost', 'yourcomment'])) {
                $titleNorm = strtolower(trim(preg_replace('/[^a-zA-Z0-9]/', '', $r['post_id'] ?? '')));
            }
            $sName = strtolower(trim(preg_replace('/[^a-zA-Z0-9]/', '', $r['sender_name'] ?? '')));
            $sUid = strtolower(trim(preg_replace('/[^a-zA-Z0-9]/', '', str_replace('student_', '', $r['sender_user_id'] ?? ''))));
            $sender = (!empty($sName) && $sName !== 'someone' && $sName !== 'user') ? $sName : $sUid;

            $content = strtolower(trim(str_replace('📷', '', $r['content'] ?? '')));
            $content = preg_replace('/\s+/', ' ', $content);
            $sig = ($type === 'like')
                ? "like|$titleNorm|$sender"
                : "comment|$titleNorm|$sender|$content";
            if (!isset($seenSigs[$sig])) {
                $seenSigs[$sig] = count($deduped);
                $deduped[] = $r;
            } else {
                $idx = $seenSigs[$sig];
                if ($r['is_read']) {
                    $deduped[$idx]['is_read'] = true;
                }
            }
        }
        echo json_encode(["status" => "success", "data" => $deduped]);
        exit();
    }

    // Action 1: Fetch recommendation model parameters and user profile
    if (isset($_GET['action']) && ($_GET['action'] === 'recommendation_params' || $_GET['action'] === 'recommendations_params')) {
        $userData = getUserAffinitiesAndHistory($conn, $user_id);
        echo json_encode([
            "status" => "success",
            "weights" => getRecommendationModelWeights(),
            "user_affinities" => $userData['affinities'],
            "recent_reads" => $userData['recent_reads']
        ]);
        exit();
    }

    // Action 2: Normalize forum categories to official 8 categories
    if (isset($_GET['action']) && $_GET['action'] === 'normalize_categories') {
        try {
            $conn->exec("UPDATE forum_posts SET category = 'Announcements' WHERE category = 'Announcement'");
            $conn->exec("UPDATE forum_posts SET category = 'General & Campus Life' WHERE category IN ('General', 'Campus Life')");
            $conn->exec("UPDATE forum_posts SET category = 'Events & Student Activities' WHERE category IN ('Clubs & Societies', 'Events')");
            $conn->exec("UPDATE forum_posts SET category = 'Academic' WHERE category = 'Academic & Courses'");
            $conn->exec("UPDATE forum_posts SET category = 'Final Year Project (FYP)' WHERE title LIKE '%FYP%' OR title LIKE '%Final Year Project%'");
            $conn->exec("UPDATE forum_posts SET category = 'Study Groups' WHERE title LIKE '%Study Group%'");
            $conn->exec("UPDATE forum_posts SET category = 'Assignments & Coursework' WHERE title LIKE '%Assignment%' OR title LIKE '%Coursework%'");
            $conn->exec("UPDATE forum_posts SET category = 'Careers & Internships' WHERE title LIKE '%Career%' OR title LIKE '%Internship%'");

            $catCounts = $conn->query("SELECT category, COUNT(*) as count FROM forum_posts GROUP BY category")->fetchAll(PDO::FETCH_ASSOC);
            echo json_encode(["status" => "success", "message" => "Categories normalized", "categories" => $catCounts]);
            exit();
        } catch (Exception $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    try {
        if ($post_id) {
            $silent = isset($_GET['silent']) && ($_GET['silent'] === '1' || $_GET['silent'] === 'true');
            if (!$silent) {
                // Increment views count in database only on initial view / non-silent view
                $conn->prepare("UPDATE forum_posts SET views = views + 1 WHERE post_id = :post_id")
                    ->execute(['post_id' => $post_id]);
            }

            // Get single post and its comments (exclude hidden or deleted posts)
            $stmt = $conn->prepare("SELECT * FROM forum_posts WHERE post_id = :post_id AND (status != 'hidden' AND status != 'deleted' OR status IS NULL)");
            $stmt->execute(['post_id' => $post_id]);
            $post = $stmt->fetch();

            if (!$post) {
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Post not found"]);
                exit();
            }

            // Check if current user has liked and saved this post
            $post['is_liked'] = false;
            $post['is_saved'] = false;
            if ($user_id) {
                $likeStmt = $conn->prepare("SELECT 1 FROM forum_post_likes WHERE post_id = :post_id AND user_id = :user_id");
                $likeStmt->execute(['post_id' => $post_id, 'user_id' => $user_id]);
                $post['is_liked'] = (bool) $likeStmt->fetchColumn();

                $saveStmt = $conn->prepare("SELECT 1 FROM forum_saved_posts WHERE post_id = :post_id AND user_id = :user_id");
                $saveStmt->execute(['post_id' => $post_id, 'user_id' => $user_id]);
                $post['is_saved'] = (bool) $saveStmt->fetchColumn();
            }

            // Handle anonymous privacy: do not show user profile or real name if anonymous
            $post['is_anonymous'] = intval($post['is_anonymous'] ?? 0);
            if ($post['is_anonymous'] == 1) {
                $post['author_name'] = 'Anonymous';
            }

            // Fetch post images in strictly preserved selection order (display_order ASC)
            $imgStmt = $conn->prepare("SELECT image_url FROM forum_images WHERE post_id = :post_id ORDER BY display_order ASC, created_at ASC, image_id ASC");
            $imgStmt->execute(['post_id' => $post_id]);
            $images = $imgStmt->fetchAll(PDO::FETCH_COLUMN);
            $post['images'] = $images ?: [];
            $post['image_url'] = !empty($images) ? $images[0] : null;

            // Fetch active comments (replies that are deleted are preserved in DB but excluded from active display)
            // Display from newest to previous based on date time
            $commentStmt = $conn->prepare("SELECT * FROM forum_comments WHERE post_id = :post_id AND status != 'deleted' ORDER BY created_at DESC, comment_id DESC");
            $commentStmt->execute(['post_id' => $post_id]);
            $comments = $commentStmt->fetchAll();

            // Fetch images and privacy for each comment
            foreach ($comments as &$comment) {
                $comment['is_anonymous'] = intval($comment['is_anonymous'] ?? 0);
                if ($comment['is_anonymous'] == 1) {
                    $comment['author_name'] = 'Anonymous';
                }

                $cImgStmt = $conn->prepare("SELECT image_url FROM forum_images WHERE comment_id = :comment_id ORDER BY display_order ASC, created_at ASC, image_id ASC");
                $cImgStmt->execute(['comment_id' => $comment['comment_id']]);
                $cImages = $cImgStmt->fetchAll(PDO::FETCH_COLUMN);
                $comment['images'] = $cImages ?: [];
            }
            unset($comment);

            $post['comments'] = $comments;
            echo json_encode(["status" => "success", "data" => $post]);
            exit();
        }

        $saved_only = isset($_GET['saved_only']) && ($_GET['saved_only'] === '1' || $_GET['saved_only'] === 'true');
        $sql = "SELECT * FROM forum_posts WHERE (status != 'hidden' AND status != 'deleted' OR status IS NULL)";
        $params = [];

        if ($saved_only && $user_id) {
            $sql .= " AND post_id IN (SELECT post_id FROM forum_saved_posts WHERE user_id = :saved_user_id)";
            $params['saved_user_id'] = $user_id;
        }

        if ($category && $category !== 'All' && $category !== 'For You') {
            $sql .= " AND (category = :category OR category LIKE :category_prefix)";
            $params['category'] = $category;
            $params['category_prefix'] = rtrim($category, 's') . '%';
        }

        // Show newest posts at the top (current to previous)
        $sql .= " ORDER BY created_at DESC, post_id DESC";

        $stmt = $conn->prepare($sql);
        $stmt->execute($params);
        $posts = $stmt->fetchAll();

        // Attach images from forum_images to each post in selection order (display_order ASC)
        $postIds = array_column($posts, 'post_id');
        $imagesByPost = [];
        $likedPostIds = [];
        $savedPostIds = [];

        if (!empty($postIds)) {
            $inClause = implode(',', array_fill(0, count($postIds), '?'));
            $imgStmt = $conn->prepare("SELECT post_id, image_url FROM forum_images WHERE post_id IN ($inClause) ORDER BY display_order ASC, created_at ASC, image_id ASC");
            $imgStmt->execute($postIds);
            while ($row = $imgStmt->fetch()) {
                $imagesByPost[$row['post_id']][] = $row['image_url'];
            }

            // Check liked and saved posts for user
            if ($user_id) {
                $likesQuery = $conn->prepare("SELECT post_id FROM forum_post_likes WHERE user_id = ? AND post_id IN ($inClause)");
                $likesParams = array_merge([$user_id], $postIds);
                $likesQuery->execute($likesParams);
                $likedPostIds = $likesQuery->fetchAll(PDO::FETCH_COLUMN);

                $savedQuery = $conn->prepare("SELECT post_id FROM forum_saved_posts WHERE user_id = ? AND post_id IN ($inClause)");
                $savedQuery->execute($likesParams);
                $savedPostIds = $savedQuery->fetchAll(PDO::FETCH_COLUMN);
            }
        }

        foreach ($posts as &$p) {
            $imgs = $imagesByPost[$p['post_id']] ?? [];
            $p['images'] = $imgs;
            $p['image_url'] = !empty($imgs) ? $imgs[0] : null;
            $p['views'] = intval($p['views'] ?? 0);
            $p['likes'] = intval($p['likes'] ?? 0);
            $p['is_liked'] = in_array($p['post_id'], $likedPostIds);
            $p['is_saved'] = in_array($p['post_id'], $savedPostIds);
            $p['is_anonymous'] = intval($p['is_anonymous'] ?? 0);
            if ($p['is_anonymous'] == 1) {
                $p['author_name'] = 'Anonymous';
            }
        }
        unset($p);

        // Apply AI Personalized Content Recommendation ranking if requested
        $isRecommendedFeed = (isset($_GET['sort']) && $_GET['sort'] === 'recommended') ||
            (isset($_GET['action']) && $_GET['action'] === 'recommendations') ||
            ($category === 'For You');

        if ($isRecommendedFeed) {
            $userData = getUserAffinitiesAndHistory($conn, $user_id);
            $weights = getRecommendationModelWeights();
            rankPostsPersonalized($posts, $weights, $userData['affinities'], $userData['recent_reads']);
        }

        echo json_encode([
            "status" => "success",
            "count" => count($posts),
            "is_personalized" => $isRecommendedFeed,
            "data" => $posts
        ]);
    } catch (Throwable $e) {
        http_response_code(500);
        echo json_encode(["status" => "error", "message" => $e->getMessage()]);
    }
} elseif ($method === 'POST') {
    $input = json_decode(file_get_contents('php://input'), true);

    // 0a. Log user real-time interaction (view, dwell time, reading history)
    if (isset($input['type']) && ($input['type'] === 'log_interaction' || $input['type'] === 'interaction')) {
        $userId = $input['user_id'] ?? null;
        $postId = $input['post_id'] ?? null;
        $category = $input['category'] ?? null;
        $interactionType = $input['interaction_type'] ?? 'view';
        $dwellSeconds = intval($input['dwell_seconds'] ?? 0);

        if (!$userId || !$postId) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing required interaction fields (user_id, post_id)"]);
            exit();
        }

        // Look up canonical category from database
        $cStmt = $conn->prepare("SELECT category FROM forum_posts WHERE post_id = :post_id");
        $cStmt->execute(['post_id' => $postId]);
        $dbCat = $cStmt->fetchColumn();
        if (!empty($dbCat)) {
            $category = $dbCat;
        }
        $category = normalizeCategoryName($category ?: 'General & Campus Life');

        try {
            $ins = $conn->prepare("INSERT INTO forum_interactions (user_id, post_id, category, interaction_type, dwell_seconds, created_at) VALUES (:user_id, :post_id, :category, :type, :dwell, NOW())");
            $ins->execute([
                'user_id' => $userId,
                'post_id' => $postId,
                'category' => $category,
                'type' => $interactionType,
                'dwell' => $dwellSeconds
            ]);

            echo json_encode([
                "status" => "success",
                "message" => "Interaction logged successfully",
                "type" => $interactionType
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 0b. AI Content Moderation Endpoint (Pre-check before publishing)
    if (isset($input['type']) && ($input['type'] === 'moderate' || $input['type'] === 'moderate_post')) {
        $title = trim($input['title'] ?? '');
        $content = trim($input['content'] ?? '');
        $images = !empty($input['images']) && is_array($input['images']) ? $input['images'] : [];

        $moderation = checkPostSafety($title, $content, $images);
        echo json_encode(array_merge(["status" => "success"], $moderation));
        exit();
    }

    // 0c. Mark notification as read
    if (isset($input['action']) && $input['action'] === 'mark_notification_read') {
        $notifId = $input['notification_id'] ?? '';
        if ($notifId) {
            $stmt = $conn->prepare("UPDATE forum_notifications SET is_read = 1 WHERE notification_id = :id");
            $stmt->execute(['id' => $notifId]);
        }
        echo json_encode(["status" => "success"]);
        exit();
    }

    // 0d. Mark all notifications as read
    if (isset($input['action']) && $input['action'] === 'mark_all_notifications_read') {
        $notifUserId = $input['user_id'] ?? '';
        if ($notifUserId) {
            $altNotifUserId = str_replace('student_', '', $notifUserId);
            $stmt = $conn->prepare("UPDATE forum_notifications SET is_read = 1 WHERE target_user_id = :u1 OR target_user_id = :u2");
            $stmt->execute(['u1' => $notifUserId, 'u2' => $altNotifUserId]);
        }
        echo json_encode(["status" => "success"]);
        exit();
    }

    // 1. Toggling a like
    if (isset($input['type']) && ($input['type'] === 'like' || $input['type'] === 'toggle_like')) {
        if (empty($input['post_id']) || empty($input['user_id'])) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing required like fields (post_id, user_id)"]);
            exit();
        }

        try {
            $postId = $input['post_id'];
            $userId = $input['user_id'];

            // Check if already liked
            $check = $conn->prepare("SELECT 1 FROM forum_post_likes WHERE post_id = :post_id AND user_id = :user_id");
            $check->execute(['post_id' => $postId, 'user_id' => $userId]);
            $alreadyLiked = (bool) $check->fetchColumn();

            if ($alreadyLiked) {
                // Unlike: remove from forum_post_likes and decrement likes
                $del = $conn->prepare("DELETE FROM forum_post_likes WHERE post_id = :post_id AND user_id = :user_id");
                $del->execute(['post_id' => $postId, 'user_id' => $userId]);

                $upd = $conn->prepare("UPDATE forum_posts SET likes = GREATEST(0, likes - 1) WHERE post_id = :post_id");
                $upd->execute(['post_id' => $postId]);
                $isLiked = false;
            } else {
                // Like: insert into forum_post_likes and increment likes
                $ins = $conn->prepare("INSERT INTO forum_post_likes (post_id, user_id) VALUES (:post_id, :user_id)");
                $ins->execute(['post_id' => $postId, 'user_id' => $userId]);

                $upd = $conn->prepare("UPDATE forum_posts SET likes = likes + 1 WHERE post_id = :post_id");
                $upd->execute(['post_id' => $postId]);
                $isLiked = true;

                // Log real-time like interaction
                try {
                    $cStmt = $conn->prepare("SELECT category FROM forum_posts WHERE post_id = :post_id");
                    $cStmt->execute(['post_id' => $postId]);
                    $lCat = $cStmt->fetchColumn() ?: 'General & Campus Life';
                    $conn->prepare("INSERT INTO forum_interactions (user_id, post_id, category, interaction_type, dwell_seconds, created_at) VALUES (?, ?, ?, 'like', 0, NOW())")
                        ->execute([$userId, $postId, $lCat]);
                } catch (Exception $e) {
                }

                // Create like notification for post author
                try {
                    $postOwnerStmt = $conn->prepare("SELECT user_id, title FROM forum_posts WHERE post_id = :post_id");
                    $postOwnerStmt->execute(['post_id' => $postId]);
                    $postOwner = $postOwnerStmt->fetch(PDO::FETCH_ASSOC);
                    if ($postOwner && !empty($postOwner['user_id'])) {
                        $ownerId = trim($postOwner['user_id']);
                        if ($ownerId !== $userId && str_replace('student_', '', $ownerId) !== str_replace('student_', '', $userId)) {
                            $uNameStmt = $conn->prepare("SELECT name FROM users WHERE user_id = :uid");
                            $uNameStmt->execute(['uid' => $userId]);
                            $senderName = $uNameStmt->fetchColumn() ?: $userId;
                            $notifId = 'NL_' . $postId . '_' . $userId;
                            $conn->prepare("
                                INSERT INTO forum_notifications 
                                (notification_id, target_user_id, sender_user_id, sender_name, post_id, post_title, type, content, is_read, created_at)
                                VALUES (?, ?, ?, ?, ?, ?, 'like', 'liked your post', 0, NOW())
                                ON DUPLICATE KEY UPDATE created_at = NOW(), is_read = 0
                            ")->execute([
                                        $notifId,
                                        $ownerId,
                                        $userId,
                                        $senderName,
                                        $postId,
                                        $postOwner['title']
                                    ]);
                        }
                    }
                } catch (Exception $e) {
                }
            }

            // Get updated like count
            $countStmt = $conn->prepare("SELECT likes FROM forum_posts WHERE post_id = :post_id");
            $countStmt->execute(['post_id' => $postId]);
            $likes = (int) $countStmt->fetchColumn();

            echo json_encode([
                "status" => "success",
                "post_id" => $postId,
                "is_liked" => $isLiked,
                "likes" => $likes
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 1b. Toggling saving / bookmarking a post
    if (isset($input['type']) && ($input['type'] === 'save' || $input['type'] === 'toggle_save')) {
        if (empty($input['post_id']) || empty($input['user_id'])) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing required save fields (post_id, user_id)"]);
            exit();
        }

        try {
            $postId = $input['post_id'];
            $userId = $input['user_id'];

            // Check if already saved
            $check = $conn->prepare("SELECT 1 FROM forum_saved_posts WHERE post_id = :post_id AND user_id = :user_id");
            $check->execute(['post_id' => $postId, 'user_id' => $userId]);
            $alreadySaved = (bool) $check->fetchColumn();

            if ($alreadySaved) {
                $del = $conn->prepare("DELETE FROM forum_saved_posts WHERE post_id = :post_id AND user_id = :user_id");
                $del->execute(['post_id' => $postId, 'user_id' => $userId]);
                $isSaved = false;
            } else {
                $ins = $conn->prepare("INSERT INTO forum_saved_posts (post_id, user_id) VALUES (:post_id, :user_id)");
                $ins->execute(['post_id' => $postId, 'user_id' => $userId]);
                $isSaved = true;

                // Log real-time save interaction
                try {
                    $cStmt = $conn->prepare("SELECT category FROM forum_posts WHERE post_id = :post_id");
                    $cStmt->execute(['post_id' => $postId]);
                    $sCat = $cStmt->fetchColumn() ?: 'General & Campus Life';
                    $conn->prepare("INSERT INTO forum_interactions (user_id, post_id, category, interaction_type, dwell_seconds, created_at) VALUES (?, ?, ?, 'save', 0, NOW())")
                        ->execute([$userId, $postId, $sCat]);
                } catch (Exception $e) {
                }
            }

            echo json_encode([
                "status" => "success",
                "post_id" => $postId,
                "is_saved" => $isSaved
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 2. Deleting a reply/comment (Soft delete: stays in database with status='deleted')
    if (isset($input['type']) && ($input['type'] === 'delete_comment' || $input['type'] === 'delete_reply')) {
        if (empty($input['comment_id']) || empty($input['user_id'])) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing required fields (comment_id, user_id)"]);
            exit();
        }

        try {
            $commentId = $input['comment_id'];
            $userId = $input['user_id'];

            // Verify comment ownership
            $checkStmt = $conn->prepare("SELECT post_id, user_id FROM forum_comments WHERE comment_id = :comment_id");
            $checkStmt->execute(['comment_id' => $commentId]);
            $comm = $checkStmt->fetch();

            if (!$comm) {
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Reply not found"]);
                exit();
            }

            $cleanCommUser = strtolower(trim(str_replace('student_', '', $comm['user_id'] ?? '')));
            $cleanReqUser = strtolower(trim(str_replace('student_', '', $userId ?? '')));
            if ($cleanCommUser !== $cleanReqUser) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Permission denied. You can only delete your own reply."]);
                exit();
            }

            // Soft delete in database
            $upd = $conn->prepare("UPDATE forum_comments SET status = 'deleted' WHERE comment_id = :comment_id");
            $upd->execute(['comment_id' => $commentId]);

            // Sync comments count on post
            $conn->prepare("UPDATE forum_posts SET comments_count = (SELECT COUNT(*) FROM forum_comments WHERE post_id = :post_id AND status = 'active') WHERE post_id = :post_id")
                ->execute(['post_id' => $comm['post_id']]);

            echo json_encode([
                "status" => "success",
                "message" => "Reply deleted (preserved in database)",
                "comment_id" => $commentId
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 2.5 Deleting a forum post (Soft delete: user who posted sets status='hidden')
    if (isset($input['type']) && ($input['type'] === 'delete_post')) {
        if (empty($input['post_id']) || empty($input['user_id'])) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing required fields (post_id, user_id)"]);
            exit();
        }

        try {
            $postId = $input['post_id'];
            $userId = $input['user_id'];

            // Verify post ownership
            $checkStmt = $conn->prepare("SELECT user_id, status FROM forum_posts WHERE post_id = :post_id");
            $checkStmt->execute(['post_id' => $postId]);
            $post = $checkStmt->fetch();

            if (!$post) {
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Post not found"]);
                exit();
            }

            $cleanPostUser = strtolower(trim(str_replace('student_', '', $post['user_id'] ?? '')));
            $cleanReqUser = strtolower(trim(str_replace('student_', '', $userId ?? '')));
            $isOwner = ($cleanPostUser === $cleanReqUser);
            if (!$isOwner) {
                // Check if both correspond to the same user in users table
                $uStmt = $conn->prepare("SELECT user_id, email, username FROM users WHERE user_id = :req_uid OR email LIKE :req_email OR username = :req_name LIMIT 1");
                $uStmt->execute([
                    'req_uid' => $userId,
                    'req_email' => $userId . '@%',
                    'req_name' => $userId
                ]);
                $uRow = $uStmt->fetch();
                if ($uRow) {
                    $uId = strtolower(trim($uRow['user_id'] ?? ''));
                    $uName = strtolower(trim($uRow['username'] ?? ''));
                    $uEmail = strtolower(trim($uRow['email'] ?? ''));
                    if ($cleanPostUser === $uId || $cleanPostUser === $uName || strpos($uEmail, $cleanPostUser) === 0) {
                        $isOwner = true;
                    }
                }
            }
            if (!$isOwner) {
                http_response_code(403);
                echo json_encode(["status" => "error", "message" => "Permission denied. You can only delete your own post."]);
                exit();
            }

            // Soft delete: set status to hidden
            $upd = $conn->prepare("UPDATE forum_posts SET status = 'hidden' WHERE post_id = :post_id");
            $upd->execute(['post_id' => $postId]);

            echo json_encode([
                "status" => "success",
                "message" => "Post deleted (status set to hidden)",
                "post_id" => $postId
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 3. Adding a reply/comment
    if (isset($input['type']) && $input['type'] === 'comment') {
        $replyImages = [];
        if (!empty($input['images']) && is_array($input['images'])) {
            $replyImages = array_values(array_filter($input['images'], function ($img) {
                return is_string($img) && trim($img) !== '';
            }));
        } elseif (!empty($input['image_url'])) {
            $replyImages = [trim($input['image_url'])];
        }

        $commentText = trim($input['content'] ?? '');
        $userId = trim($input['user_id'] ?? '');

        // Resolve user_id if client passed email, username, author name, or firebase_uid instead of numeric ID
        $uStmt = $conn->prepare("SELECT user_id FROM users WHERE user_id = :uid OR email = :email OR email LIKE :email_prefix OR firebase_uid = :fuid OR name = :name LIMIT 1");
        $uStmt->execute([
            'uid' => $userId,
            'email' => $userId,
            'email_prefix' => $userId . '@%',
            'fuid' => $userId,
            'name' => $input['author_name'] ?? ''
        ]);
        $foundUid = $uStmt->fetchColumn();
        if ($foundUid) {
            $userId = $foundUid;
        }
        $input['user_id'] = $userId;

        if (empty($input['post_id']) || empty($input['user_id']) || ($commentText === '' && empty($replyImages))) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing required comment fields"]);
            exit();
        }

        // Enforce AI Content Moderation on Replies / Comments
        $safety = checkPostSafety('', $commentText, $replyImages);
        if (!$safety['is_safe']) {
            http_response_code(422);
            $replyViolations = array_map(function ($v) {
                if (($v['field'] ?? '') === 'Content') {
                    $v['field'] = 'Reply';
                }
                return $v;
            }, $safety['violations']);

            echo json_encode([
                "status" => "error",
                "code" => "CONTENT_VIOLATION",
                "message" => "Reply blocked by AI Content Moderation.",
                "violations" => $replyViolations,
                "remarks" => $safety['remarks']
            ]);
            exit();
        }

        try {
            // Check if user is the post author
            $pStmt = $conn->prepare("SELECT user_id FROM forum_posts WHERE post_id = :post_id");
            $pStmt->execute(['post_id' => $input['post_id']]);
            $postAuthorId = $pStmt->fetchColumn();

            $isPostAuthor = ($postAuthorId && $postAuthorId === $input['user_id']);
            // Rule: The Author cannot reply anonymously
            $isAnonymous = $isPostAuthor ? 0 : (!empty($input['is_anonymous']) ? 1 : 0);

            // Sequential comment_id C000000001 matching standard schema
            $stmtCId = $conn->query("SELECT comment_id FROM forum_comments WHERE comment_id REGEXP '^C[0-9]{9}$' ORDER BY comment_id DESC LIMIT 1");
            $lastCId = $stmtCId->fetchColumn();
            if ($lastCId && preg_match('/^C(\d+)$/', $lastCId, $cm)) {
                $nextCNum = intval($cm[1]) + 1;
                $commentId = 'C' . str_pad($nextCNum, 9, '0', STR_PAD_LEFT);
            } else {
                $commentId = 'C000000001';
            }

            $parentId = !empty($input['parent_id']) ? trim($input['parent_id']) : null;

            $stmt = $conn->prepare("INSERT INTO forum_comments (comment_id, post_id, parent_id, content, user_id, author_name, status, is_anonymous, created_at) 
                VALUES (:comment_id, :post_id, :parent_id, :content, :user_id, :author_name, :status, :is_anonymous, NOW())");

            $stmt->execute([
                'comment_id' => $commentId,
                'post_id' => $input['post_id'],
                'parent_id' => $parentId,
                'content' => $commentText,
                'user_id' => $input['user_id'],
                'author_name' => $input['author_name'] ?? 'Student User',
                'status' => 'active',
                'is_anonymous' => $isAnonymous,
            ]);

            // Save comment images in selection order
            $images = $replyImages;

            if (!empty($images)) {
                // Generate sequential image_id IMG000000001 matching standard schema
                $stmtImg = $conn->query("SELECT image_id FROM forum_images WHERE image_id REGEXP '^IMG[0-9]{9}$' ORDER BY image_id DESC LIMIT 1");
                $lastImg = $stmtImg->fetchColumn();
                $nextImgNum = 1;
                if ($lastImg && preg_match('/^IMG(\d+)$/', $lastImg, $im)) {
                    $nextImgNum = intval($im[1]) + 1;
                }

                $imgStmt = $conn->prepare("INSERT INTO forum_images (image_id, post_id, comment_id, image_url, display_order, created_at) VALUES (:image_id, NULL, :comment_id, :image_url, :display_order, NOW())");
                $order = 0;
                foreach ($images as $img) {
                    if (!empty($img)) {
                        $imgId = 'IMG' . str_pad($nextImgNum++, 9, '0', STR_PAD_LEFT);
                        $imgStmt->execute([
                            'image_id' => $imgId,
                            'comment_id' => $commentId,
                            'image_url' => $img,
                            'display_order' => $order++
                        ]);
                    }
                }
            }

            // Sync post comments count
            $conn->prepare("UPDATE forum_posts SET comments_count = (SELECT COUNT(*) FROM forum_comments WHERE post_id = :post_id AND status = 'active') WHERE post_id = :post_id")
                ->execute(['post_id' => $input['post_id']]);

            // Create notification for post author if commenter is not post author
            try {
                $postOwnerStmt = $conn->prepare("SELECT user_id, title FROM forum_posts WHERE post_id = :post_id");
                $postOwnerStmt->execute(['post_id' => $input['post_id']]);
                $postOwner = $postOwnerStmt->fetch(PDO::FETCH_ASSOC);
                if ($postOwner && !empty($postOwner['user_id'])) {
                    $ownerId = trim($postOwner['user_id']);
                    $commenterId = trim($input['user_id']);
                    if ($ownerId !== $commenterId && str_replace('student_', '', $ownerId) !== str_replace('student_', '', $commenterId)) {
                        $notifId = 'NC_' . $commentId;
                        $notifContent = $commentText !== '' ? $commentText : ('📷 Sent ' . count($images) . ' photos');
                        $conn->prepare("
                            INSERT IGNORE INTO forum_notifications 
                            (notification_id, target_user_id, sender_user_id, sender_name, post_id, post_title, type, content, is_read, created_at)
                            VALUES (?, ?, ?, ?, ?, ?, 'comment', ?, 0, NOW())
                        ")->execute([
                                    $notifId,
                                    $ownerId,
                                    $commenterId,
                                    $isAnonymous ? 'Anonymous' : ($input['author_name'] ?? 'Student User'),
                                    $input['post_id'],
                                    $postOwner['title'],
                                    $notifContent
                                ]);
                    }
                }
            } catch (Exception $e) {
            }

            http_response_code(201);
            echo json_encode([
                "status" => "success",
                "message" => "Comment added",
                "comment_id" => $commentId,
                "parent_id" => $parentId,
                "is_anonymous" => (bool) $isAnonymous,
                "is_author" => $isPostAuthor,
                "images" => $images
            ]);
            exit();
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
            exit();
        }
    }

    // 4. Creating a post
    $hasImage = (!empty($input['images']) && is_array($input['images']) && count($input['images']) > 0) || !empty($input['image_url']);
    if (!$input || empty($input['title']) || empty($input['content']) || empty($input['user_id']) || !$hasImage) {
        http_response_code(400);
        echo json_encode(["status" => "error", "message" => "Missing required post fields (title, content, user_id, and at least one image)"]);
        exit();
    }

    // Enforce AI Content & Image Safety Moderation Check
    $imagesToCheck = [];
    if (!empty($input['images']) && is_array($input['images'])) {
        $imagesToCheck = $input['images'];
    } elseif (!empty($input['image_url'])) {
        $imagesToCheck = [$input['image_url']];
    }

    $safety = checkPostSafety($input['title'], $input['content'], $imagesToCheck);
    if (!$safety['is_safe']) {
        http_response_code(422);
        echo json_encode([
            "status" => "error",
            "code" => "CONTENT_VIOLATION",
            "message" => "Post blocked by AI Content Moderation.",
            "violations" => $safety['violations'],
            "remarks" => $safety['remarks']
        ]);
        exit();
    }

    try {
        // Generate formatted post_id F0000000XX matching existing records
        $postId = null;
        try {
            $stmtId = $conn->query("SELECT post_id FROM forum_posts WHERE post_id REGEXP '^F[0-9]{1,9}$' ORDER BY CAST(SUBSTRING(post_id, 2) AS UNSIGNED) DESC LIMIT 1");
            $lastId = $stmtId ? $stmtId->fetchColumn() : null;
            if ($lastId && preg_match('/^F(\d+)$/', $lastId, $m)) {
                $nextNum = intval($m[1]) + 1;
                $postId = 'F' . str_pad($nextNum, 9, '0', STR_PAD_LEFT);
            }
        } catch (Throwable $t) {}

        if (empty($postId)) {
            $postId = $input['post_id'] ?? ('F' . str_pad(time() % 1000000000, 9, '0', STR_PAD_LEFT));
        }

        $rawTitle = trim($input['title'] ?? '');
        $rawContent = trim($input['content'] ?? '');
        $title = function_exists('mb_substr') ? mb_substr($rawTitle, 0, 200) : substr($rawTitle, 0, 200);
        $content = function_exists('mb_substr') ? mb_substr($rawContent, 0, 3000) : substr($rawContent, 0, 3000);
        $rawUserId = trim($input['user_id'] ?? '');
        $uStmt = $conn->prepare("SELECT user_id, role, permissions FROM users WHERE user_id = :uid OR email = :email OR email LIKE :email_prefix OR firebase_uid = :fuid OR name = :name LIMIT 1");
        $uStmt->execute([
            'uid' => $rawUserId,
            'email' => $rawUserId,
            'email_prefix' => $rawUserId . '@%',
            'fuid' => $rawUserId,
            'name' => $input['author_name'] ?? ''
        ]);
        $userRow = $uStmt->fetch();
        $userId = $userRow ? $userRow['user_id'] : $rawUserId;
        $authorName = trim($input['author_name'] ?? 'Student');
        $rawCat = trim($input['category'] ?? 'General & Campus Life');
        if ($rawCat === 'General' || $rawCat === 'Campus Life') $rawCat = 'General & Campus Life';
        if ($rawCat === 'Announcement') $rawCat = 'Announcements';
        if ($rawCat === 'Events' || $rawCat === 'Clubs & Societies') $rawCat = 'Events & Student Activities';
        if ($rawCat === 'Academic & Courses') $rawCat = 'Academic';
        $validCats = [
            'Announcements',
            'Academic',
            'Assignments & Coursework',
            'Final Year Project (FYP)',
            'Study Groups',
            'General & Campus Life',
            'Events & Student Activities',
            'Careers & Internships'
        ];
        $category = in_array($rawCat, $validCats) ? $rawCat : 'General & Campus Life';

        // Enforce restriction: Students and Staff are NOT allowed to select Announcements category
        if ($category === 'Announcements') {
            $uRole = strtolower($userRow['role'] ?? '');
            $uId = strtoupper($userId);
            $firstChar = substr($uId, 0, 1);
            $isStudent = ($uRole === 'student') || (!empty($uId) && $firstChar !== 'S' && $firstChar !== 'A');
            $isStaff = ($uRole === 'staff') || ($firstChar === 'S');
            $isAdmin = ($uRole === 'admin' || $uRole === 'administrator' || $firstChar === 'A' || stripos($userRow['permissions'] ?? '', 'ADMIN') !== false);

            if (($isStudent || $isStaff) && !$isAdmin) {
                http_response_code(403);
                echo json_encode([
                    "status" => "error",
                    "code" => "FORBIDDEN_CATEGORY",
                    "message" => "Students and staff are not allowed to select the Announcements category. Announcements are reserved for official campus administration."
                ]);
                exit();
            }
        }
        $status = trim($input['status'] ?? 'active');
        $isAnonymous = !empty($input['is_anonymous']) ? 1 : 0;

        $stmt = $conn->prepare("INSERT INTO forum_posts 
            (post_id, title, content, user_id, author_name, category, status, is_anonymous, comments_count, views, likes, created_at, updated_at) 
            VALUES (:post_id, :title, :content, :user_id, :author_name, :category, :status, :is_anonymous, 0, 0, 0, NOW(), NOW())");

        $stmt->execute([
            'post_id' => $postId,
            'title' => $title,
            'content' => $content,
            'user_id' => $userId,
            'author_name' => $authorName,
            'category' => $category,
            'status' => $status,
            'is_anonymous' => $isAnonymous,
        ]);

        // Save post images into forum_images table (max 12 images) following exact selection order
        $images = [];
        if (!empty($input['images']) && is_array($input['images'])) {
            $images = $input['images'];
        } elseif (!empty($input['image_url'])) {
            $images = [$input['image_url']];
        }

        // Enforce maximum 12 images limit
        if (count($images) > 12) {
            $images = array_slice($images, 0, 12);
        }

        if (!empty($images)) {
            // Generate sequential image_id IMG000000001 matching standard schema
            $stmtImg = $conn->query("SELECT image_id FROM forum_images WHERE image_id REGEXP '^IMG[0-9]{9}$' ORDER BY image_id DESC LIMIT 1");
            $lastImg = $stmtImg->fetchColumn();
            $nextImgNum = 1;
            if ($lastImg && preg_match('/^IMG(\d+)$/', $lastImg, $im)) {
                $nextImgNum = intval($im[1]) + 1;
            }

            $imgStmt = $conn->prepare("INSERT INTO forum_images (image_id, post_id, comment_id, image_url, display_order, created_at) VALUES (:image_id, :post_id, NULL, :image_url, :display_order, NOW())");
            $order = 0;
            foreach ($images as $img) {
                if (!empty($img)) {
                    $imgId = 'IMG' . str_pad($nextImgNum++, 9, '0', STR_PAD_LEFT);
                    $imgStmt->execute([
                        'image_id' => $imgId,
                        'post_id' => $postId,
                        'image_url' => $img,
                        'display_order' => $order++
                    ]);
                }
            }
        }

        http_response_code(201);
        echo json_encode([
            "status" => "success",
            "message" => "Forum post created successfully",
            "post_id" => $postId,
            "is_anonymous" => (bool) $isAnonymous,
            "images" => $images
        ]);
    } catch (Throwable $e) {
        http_response_code(500);
        echo json_encode(["status" => "error", "message" => $e->getMessage()]);
    }
}
?>