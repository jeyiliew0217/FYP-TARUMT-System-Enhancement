<?php
require_once __DIR__ . '/config/db.php';

try {
    // Check tables in database
    $stmt = $conn->query("SHOW TABLES");
    $tables = $stmt->fetchAll(PDO::FETCH_COLUMN);

    echo json_encode([
        "status" => "success",
        "message" => "Successfully connected to database!",
        "database" => $connected_db,
        "tables_count" => count($tables),
        "tables" => $tables,
        "server_time" => date("Y-m-d H:i:s")
    ], JSON_PRETTY_PRINT);
} catch (PDOException $e) {
    http_response_code(500);
    echo json_encode([
        "status" => "error",
        "message" => $e->getMessage()
    ]);
}
?>
