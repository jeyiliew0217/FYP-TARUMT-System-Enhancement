<?php
// Set application timezone to Malaysia / TAR UMT (UTC+8)
date_default_timezone_set('Asia/Kuala_Lumpur');

// CORS Headers to allow requests from Flutter (mobile/web)
header("Access-Control-Allow-Origin: *");
header("Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS");
header("Access-Control-Allow-Headers: Content-Type, Authorization, X-Requested-With");
header("Content-Type: application/json; charset=UTF-8");

// Handle preflight OPTIONS request
if (isset($_SERVER['REQUEST_METHOD']) && $_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(200);
    exit();
}

$conn = null;
$connected_db = "";

// Strictly AWS RDS Production Database configurations:
// 1. Direct RDS connection (when running deployed on EC2)
// 2. SSH Tunnel connection (when developing on local laptop via port 3307)
$isWindows = (PHP_OS_FAMILY === 'Windows' || DIRECTORY_SEPARATOR === '\\');

$directConfig = [
    "name" => "AWS RDS (Direct)",
    "host" => "tarumt-fyp-db.cdaoqoou68o9.ap-southeast-2.rds.amazonaws.com",
    "port" => "3306",
    "db_name" => "tarumt_fyp_db",
    "username" => "mobile_dev",
    "password" => "tarumtfyp123"
];

$tunnelConfig = [
    "name" => "AWS RDS (Local SSH Tunnel)",
    "host" => "127.0.0.1",
    "port" => "3307",
    "db_name" => "tarumt_fyp_db",
    "username" => "mobile_dev",
    "password" => "tarumtfyp123"
];

// Pure AWS RDS: Local XAMPP completely eliminated
$configs = $isWindows 
    ? [$tunnelConfig, $directConfig]
    : [$directConfig, $tunnelConfig];

foreach ($configs as $cfg) {
    try {
        $dsn = "mysql:host=" . $cfg["host"] . ";port=" . $cfg["port"] . ";dbname=" . $cfg["db_name"] . ";charset=utf8mb4";
        $options = [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_TIMEOUT => 2, // 2-second timeout to test connection fast
        ];
        $conn = new PDO($dsn, $cfg["username"], $cfg["password"], $options);
        $conn->exec("SET time_zone = '+08:00'");
        $connected_db = $cfg["name"] . " -> " . $cfg["db_name"] . " (" . $cfg["host"] . ":" . $cfg["port"] . ")";
        break;
    } catch (PDOException $e) {
        $conn = null;
    }
}

if (!$conn) {
    http_response_code(500);
    echo json_encode([
        "status" => "error",
        "message" => "Database Connection Failed: Unable to connect to AWS RDS (mobile_dev) or local database."
    ]);
    exit();
}
?>
