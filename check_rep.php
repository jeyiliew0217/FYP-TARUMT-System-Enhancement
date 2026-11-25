<?php
require_once __DIR__ . '/backend/tarumt_api/config/db.php';
$stmt = $conn->query("SELECT request_id, supporting_document, document_url, LEFT(document_data, 100) as dat, LENGTH(document_data) as len FROM replacement_class_requests WHERE request_id = 'REQ0000012'");
$r = $stmt->fetch(PDO::FETCH_ASSOC);
print_r($r);
