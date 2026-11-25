<?php
require_once __DIR__ . '/../config/db.php';

$method = $_SERVER['REQUEST_METHOD'];
$user_id = $_GET['user_id'] ?? $_GET['id'] ?? $_GET['email'] ?? null;

if ($method === 'POST') {
    $input = json_decode(file_get_contents('php://input'), true);
    if (!empty($input['user_id'])) {
        $user_id = $input['user_id'];
    } elseif (!empty($input['id'])) {
        $user_id = $input['id'];
    } elseif (!empty($input['email'])) {
        $user_id = $input['email'];
    }
}

if (!$user_id) {
    http_response_code(400);
    echo json_encode(["status" => "error", "message" => "Missing user_id parameter"]);
    exit();
}

try {
    $cleanId = trim($user_id);
    $stmt = $conn->prepare("SELECT user_id, name, email, role, permissions, firebase_uid, status, department, course, `year`, semester, batch, `group` 
        FROM users 
        WHERE user_id = :user_id 
           OR email = :email 
           OR email LIKE :email_prefix 
           OR firebase_uid = :firebase_uid
        LIMIT 1");
    $stmt->execute([
        'user_id' => $cleanId,
        'email' => $cleanId,
        'email_prefix' => $cleanId . '@%',
        'firebase_uid' => $cleanId
    ]);
    $user = $stmt->fetch();

    if ($user) {
        $defaultPerm = (strtolower($user['role'] ?? '') === 'staff') ? 'STAFF_ACCESS' : 'STUDENT_ACCESS';
        $nameParts = preg_split('/\s+/', trim($user['name'] ?? ''));
        $initials = '';
        foreach (array_slice($nameParts, 0, 2) as $p) {
            if (!empty($p)) $initials .= strtoupper($p[0]);
        }
        if (empty($initials)) {
            $initials = (strtolower($user['role'] ?? '') === 'staff') ? 'AS' : 'SU';
        }

        echo json_encode([
            "status" => "success",
            "data" => [
                "user_id" => $user['user_id'],
                "id" => $user['user_id'],
                "name" => $user['name'],
                "avatar" => $initials,
                "email" => $user['email'],
                "role" => strtolower($user['role']),
                "permissions" => !empty($user['permissions']) ? $user['permissions'] : $defaultPerm,
                "firebase_uid" => $user['firebase_uid'] ?? null,
                "status" => $user['status'],
                "department" => $user['department'],
                "course" => $user['course'],
                "year" => $user['year'] !== null ? (int)$user['year'] : null,
                "semester" => $user['semester'] !== null ? (int)$user['semester'] : null,
                "batch" => $user['batch'],
                "group" => $user['group']
            ]
        ]);
    } else {
        http_response_code(404);
        echo json_encode(["status" => "error", "message" => "User '$user_id' not found in database"]);
    }
} catch (PDOException $e) {
    http_response_code(500);
    echo json_encode(["status" => "error", "message" => $e->getMessage()]);
}
?>
