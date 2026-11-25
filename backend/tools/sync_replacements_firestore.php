<?php
require_once __DIR__ . '/../tarumt_api/config/db.php';
global $conn;

$key = 'AIzaSyDijVj2Ulo8TcAhgIOYlGvOa8byxvA4dzM';
$project = 'tarumt-fyp-firebase';
$base = "https://firestore.googleapis.com/v1/projects/$project/databases/(default)/documents/replacement_class_requests";

$rows = $conn->query("SELECT * FROM replacement_class_requests ORDER BY request_id")->fetchAll(PDO::FETCH_ASSOC);
echo "Total replacement requests to sync: " . count($rows) . "\n";

$synced = 0;
$failed = 0;

foreach ($rows as $r) {
    $fields = [
        'request_id' => ['stringValue' => (string) $r['request_id']],
        'id' => ['stringValue' => (string) $r['request_id']],
        'user_id' => ['stringValue' => (string) $r['user_id']],
        'staff_user_id' => ['stringValue' => (string) $r['user_id']],
        'staff_name' => ['stringValue' => (string) ($r['staff_name'] ?? 'Faculty Lecturer')],
        'slot_id' => ['stringValue' => (string) $r['slot_id']],
        'week_number' => ['integerValue' => (string) ($r['week_number'] ?? 3)],
        'course_code' => ['stringValue' => (string) $r['course_code']],
        'course_name' => ['stringValue' => (string) $r['course_name']],
        'class_type' => ['stringValue' => (string) $r['class_type']],
        'original_date' => ['stringValue' => (string) $r['original_date']],
        'original_time' => ['stringValue' => (string) $r['original_time']],
        'replacement_date' => ['stringValue' => (string) $r['replacement_date']],
        'replacement_time' => ['stringValue' => (string) $r['replacement_time']],
        'venue' => ['stringValue' => (string) $r['venue']],
        'reason' => ['stringValue' => (string) ($r['reason'] ?? 'Course Schedule Adjustment')],
        'status' => ['stringValue' => (string) $r['status']],
        'reviewed_by' => ['stringValue' => (string) ($r['reviewed_by'] ?? 'Faculty Administrator')],
        'remarks' => ['stringValue' => (string) ($r['remarks'] ?? 'Schedule verified')],
        'created_at' => ['stringValue' => (string) $r['created_at']],
        'updated_at' => ['stringValue' => (string) $r['updated_at']]
    ];

    if (!empty($r['supporting_document'])) {
        $fields['supporting_document'] = ['stringValue' => (string) $r['supporting_document']];
    }
    if (!empty($r['pdf_document'])) {
        $fields['pdf_document'] = ['stringValue' => (string) $r['pdf_document']];
    }
    if (!empty($r['document_url'])) {
        $fields['document_url'] = ['stringValue' => (string) $r['document_url']];
    }

    $url = "$base/{$r['request_id']}?key=$key";
    $ctx = stream_context_create([
        'http' => [
            'method' => 'PATCH',
            'header' => "Content-Type: application/json\r\n",
            'content' => json_encode(['fields' => $fields]),
            'ignore_errors' => true,
            'timeout' => 20
        ]
    ]);

    $res = @file_get_contents($url, false, $ctx);
    $statusLine = $http_response_header[0] ?? 'no response';

    if (strpos($statusLine, '200') !== false) {
        $synced++;
        echo "✓ Synced {$r['request_id']} ({$r['user_id']} | {$r['course_code']} | {$r['replacement_date']} {$r['replacement_time']})\n";
    } else {
        $failed++;
        echo "✗ Failed {$r['request_id']}: $statusLine\n";
    }

    // Small delay between requests to be respectful of quota
    usleep(80000); // 80ms
}

echo "\nSync Complete: $synced succeeded, $failed failed.\n";
