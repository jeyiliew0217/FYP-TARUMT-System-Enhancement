<?php
// backend/tarumt_api/api/maintenance_sync.php
// Comprehensive script to:
// 1. Normalize all forum_posts categories to match kForumCategories
// 2. Ensure every single forum post has a high-quality image in forum_images
// 3. Mark all students with ended classes in student_attendance_records with Leave, Present, Absent
//
// Can be executed via CLI: php maintenance_sync.php
// Or via HTTP: http://3.106.236.66/tarumt_api/api/maintenance_sync.php

header("Content-Type: application/json; charset=UTF-8");
header("Access-Control-Allow-Origin: *");

require_once __DIR__ . '/../config/db.php';
global $conn;

if (!$conn) {
    http_response_code(500);
    echo json_encode(["status" => "error", "message" => "Database connection failed"]);
    exit();
}

$response = [
    "status" => "success",
    "timestamp" => date("Y-m-d H:i:s"),
    "forum_updates" => [],
    "forum_images_added" => 0,
    "attendance_records_created" => 0,
    "attendance_records_updated" => 0,
    "summary" => []
];

// =========================================================================
// SECTION 1: NORMALIZE FORUM CATEGORIES
// =========================================================================
// Valid categories:
// - Announcements
// - Academic
// - Assignments & Coursework
// - Final Year Project (FYP)
// - Study Groups
// - General & Campus Life
// - Events & Student Activities
// - Careers & Internships

try {
    // 1. Specific title-based mappings for best categorization
    $conn->exec("UPDATE forum_posts SET category = 'Final Year Project (FYP)' WHERE title LIKE '%FYP%' OR title LIKE '%Final Year Project%'");
    $conn->exec("UPDATE forum_posts SET category = 'Study Groups' WHERE title LIKE '%Study Group%'");
    $conn->exec("UPDATE forum_posts SET category = 'Assignments & Coursework' WHERE title LIKE '%Assignment%' OR title LIKE '%Normalization%' OR title LIKE '%Coursework%'");
    $conn->exec("UPDATE forum_posts SET category = 'Careers & Internships' WHERE title LIKE '%Career%' OR title LIKE '%Internship%' OR title LIKE '%Recruitment%'");
    $conn->exec("UPDATE forum_posts SET category = 'Events & Student Activities' WHERE title LIKE '%Hackathon%' OR title LIKE '%Workshop%' OR title LIKE '%Exhibition%' OR title LIKE '%Club%' OR title LIKE '%Robotics%' OR title LIKE '%Sprint%'");
    $conn->exec("UPDATE forum_posts SET category = 'Academic' WHERE title LIKE '%Exam%' OR title LIKE '%Networking Lab%' OR title LIKE '%ER Diagram%' OR title LIKE '%Revision%' OR title LIKE '%Resources for Mobile%';");
    $conn->exec("UPDATE forum_posts SET category = 'Announcements' WHERE (title LIKE '%Library%' OR title LIKE '%Schedule Update%' OR title LIKE '%Recycling%') AND category IN ('Announcement', 'Announcements', 'General');");

    // 2. Normalize legacy category names
    $conn->exec("UPDATE forum_posts SET category = 'Announcements' WHERE category = 'Announcement'");
    $conn->exec("UPDATE forum_posts SET category = 'General & Campus Life' WHERE category IN ('General', 'Campus Life')");
    $conn->exec("UPDATE forum_posts SET category = 'Events & Student Activities' WHERE category IN ('Clubs & Societies', 'Events')");

    $catCounts = $conn->query("SELECT category, COUNT(*) as count FROM forum_posts GROUP BY category")->fetchAll(PDO::FETCH_ASSOC);
    $response["forum_categories"] = $catCounts;
} catch (Exception $e) {
    $response["forum_updates"]["error"] = $e->getMessage();
}

// =========================================================================
// SECTION 2: ENSURE EVERY FORUM POST HAS AT LEAST ONE IMAGE
// =========================================================================
$categoryImagePool = [
    'Academic' => [
        'https://images.unsplash.com/photo-1523240795612-9a054b0db644?w=800&q=80',
        'https://images.unsplash.com/photo-1516321318423-f06f85e504b3?w=800&q=80',
        'https://images.unsplash.com/photo-1509062522246-3755977927d7?w=800&q=80',
        'https://images.unsplash.com/photo-1434030216411-0b793f4b4173?w=800&q=80'
    ],
    'Assignments & Coursework' => [
        'https://images.unsplash.com/photo-1461749280684-dccba630e2f6?w=800&q=80',
        'https://images.unsplash.com/photo-1555066931-4365d14bab8c?w=800&q=80',
        'https://images.unsplash.com/photo-1498050108023-c5249f4df085?w=800&q=80'
    ],
    'Final Year Project (FYP)' => [
        'https://images.unsplash.com/photo-1531403009284-440f080d1e12?w=800&q=80',
        'https://images.unsplash.com/photo-1522071820081-009f0129c71c?w=800&q=80',
        'https://images.unsplash.com/photo-1552664730-d307ca884978?w=800&q=80'
    ],
    'Study Groups' => [
        'https://images.unsplash.com/photo-1522202176988-66273c2fd55f?w=800&q=80',
        'https://images.unsplash.com/photo-1529156069898-49953e39b3ac?w=800&q=80',
        'https://images.unsplash.com/photo-1523240795612-9a054b0db644?w=800&q=80'
    ],
    'General & Campus Life' => [
        'https://images.unsplash.com/photo-1541339907198-e08756dedf3f?w=800&q=80',
        'https://images.unsplash.com/photo-1517245386807-bb43f82c33c4?w=800&q=80',
        'https://images.unsplash.com/photo-1568792923760-d70635a89fa7?w=800&q=80',
        'https://images.unsplash.com/photo-1574629810360-7efbbe195018?w=800&q=80'
    ],
    'Events & Student Activities' => [
        'https://images.unsplash.com/photo-1511578314322-379afb476865?w=800&q=80',
        'https://images.unsplash.com/photo-1540575467063-178a50c2df87?w=800&q=80',
        'https://images.unsplash.com/photo-1492684223066-81342ee5ff30?w=800&q=80'
    ],
    'Careers & Internships' => [
        'https://images.unsplash.com/photo-1521737711867-e3b97375f902?w=800&q=80',
        'https://images.unsplash.com/photo-1551836022-d5d88e9218df?w=800&q=80'
    ],
    'Announcements' => [
        'https://images.unsplash.com/photo-1562774053-701939374585?w=800&q=80',
        'https://images.unsplash.com/photo-1524995997946-a1c2e315a42f?w=800&q=80'
    ]
];

try {
    // Find all posts that do not have an image in forum_images
    $postsWithoutImg = $conn->query("
        SELECT p.post_id, p.category, p.title 
        FROM forum_posts p 
        LEFT JOIN forum_images fi ON p.post_id = fi.post_id AND fi.image_url IS NOT NULL AND fi.image_url != ''
        WHERE fi.image_id IS NULL
    ")->fetchAll(PDO::FETCH_ASSOC);

    $imgInsert = $conn->prepare("INSERT INTO forum_images (image_id, post_id, comment_id, image_url, display_order, created_at) VALUES (:image_id, :post_id, NULL, :image_url, 0, NOW())");

    $addedCount = 0;
    foreach ($postsWithoutImg as $idx => $p) {
        $postId = $p['post_id'];
        $cat = $p['category'];
        $pool = $categoryImagePool[$cat] ?? $categoryImagePool['General & Campus Life'];
        $selectedUrl = $pool[$idx % count($pool)];

        $imgId = "FIMG_" . $postId . "_1";
        $imgInsert->execute([
            'image_id' => $imgId,
            'post_id' => $postId,
            'image_url' => $selectedUrl
        ]);
        $addedCount++;
    }
    $response["forum_images_added"] = $addedCount;
} catch (Exception $e) {
    $response["forum_images_error"] = $e->getMessage();
}

// =========================================================================
// SECTION 3: MARK ALL ENDED CLASSES FOR STUDENTS WITH LEAVE / PRESENT / ABSENT
// =========================================================================
try {
    $semesterStart = new DateTime('2026-11-02 00:00:00');
    // Reference date/time for "ended classes": Saturday Nov 21, 2026 13:00 (1:00 PM)
    $now = new DateTime('2026-11-21 13:00:00');

    $dayMap = [
        'Monday' => 1,
        'Tuesday' => 2,
        'Wednesday' => 3,
        'Thursday' => 4,
        'Friday' => 5,
        'Saturday' => 6,
        'Sunday' => 7
    ];

    // Auto-approve the pending 3-day leave application for 2500001 (2026-11-02 to 2026-11-04) if present
    $conn->exec("UPDATE leave_applications SET status = 'Approved', admin_remarks = 'Approved by Faculty Office' WHERE student_id = '2500001' AND start_date = '2026-11-02' AND status = 'Pending'");

    // 1. Fetch all students
    $students = $conn->query("SELECT user_id, name, course, year, semester, `group` FROM users WHERE role = 'Student' ORDER BY user_id")->fetchAll(PDO::FETCH_ASSOC);

    // 2. Fetch all approved leaves
    $allLeaves = $conn->query("SELECT student_id, start_date, end_date, reason FROM leave_applications WHERE status = 'Approved'")->fetchAll(PDO::FETCH_ASSOC);

    // 3. Fetch all approved replacements
    $allReps = $conn->query("SELECT request_id, slot_id, original_date, original_time, replacement_date, replacement_time, status FROM replacement_class_requests WHERE status = 'Approved'")->fetchAll(PDO::FETCH_ASSOC);

    // Replaced map: [slot_id_original_date] => rep
    $replacedMap = [];
    foreach ($allReps as $rep) {
        $replacedMap[$rep['slot_id'] . '_' . $rep['original_date']] = $rep;
    }

    $recordsCreated = 0;
    $recordsUpdated = 0;

    $stmtCheck = $conn->prepare("SELECT record_id, status FROM student_attendance_records WHERE slot_id = :slot_id AND session_date = :session_date AND student_user_id = :student_id");
    $stmtInsert = $conn->prepare("INSERT INTO student_attendance_records (record_id, slot_id, session_date, student_user_id, code_used, status, marked_at, remark) VALUES (:record_id, :slot_id, :session_date, :student_id, 'PASSCODE', :status, :marked_at, :remark)");
    $stmtUpdate = $conn->prepare("UPDATE student_attendance_records SET status = :status, remark = :remark, marked_at = :marked_at WHERE record_id = :record_id");

    foreach ($students as $stu) {
        $studentId = $stu['user_id'];

        // Get student's enrolled slots
        $enrStmt = $conn->prepare("SELECT ts.slot_id, ts.course_code, ts.subject, ts.type, ts.day_of_week, ts.time_slot 
            FROM student_timetable_enrolments ste 
            INNER JOIN timetable_slots ts ON ste.slot_id = ts.slot_id 
            WHERE ste.student_user_id = :student_id");
        $enrStmt->execute(['student_id' => $studentId]);
        $enrolledSlots = $enrStmt->fetchAll(PDO::FETCH_ASSOC);

        // Get student's approved leaves
        $studentLeaves = array_filter($allLeaves, fn($l) => $l['student_id'] === $studentId);

        // Build list of ended class occurrences across Weeks 1 to 3
        foreach ($enrolledSlots as $slot) {
            $slotId = $slot['slot_id'];
            $dayName = $slot['day_of_week'];
            $timeSlot = $slot['time_slot'];
            $dayNum = $dayMap[$dayName] ?? 1;

            // Extract start and end times
            $parts = explode('-', $timeSlot);
            $startStr = trim($parts[0] ?? '08:00');
            $endStr = trim($parts[1] ?? '10:00');

            for ($w = 1; $w <= 3; $w++) {
                $daysOffset = ($w - 1) * 7 + ($dayNum - 1);
                $slotDate = clone $semesterStart;
                $slotDate->modify("+{$daysOffset} days");
                $sessionDate = $slotDate->format('Y-m-d');

                // Skip if this class date is in the future relative to Nov 21, 2026
                if ($sessionDate > '2026-11-21') {
                    continue;
                }

                // If class is today (Nov 21, 2026), check if class end time has passed 13:00
                if ($sessionDate === '2026-11-21') {
                    $slotEndDateTime = new DateTime("{$sessionDate} {$endStr}:00");
                    if ($slotEndDateTime > $now) {
                        // Class has not ended yet!
                        continue;
                    }
                }

                // If original slot was replaced by an approved replacement, skip the original slot occurrence
                $repKey = $slotId . '_' . $sessionDate;
                if (isset($replacedMap[$repKey])) {
                    continue;
                }

                // Check for approved leave covering this sessionDate
                $matchingLeave = null;
                foreach ($studentLeaves as $al) {
                    if ($sessionDate >= $al['start_date'] && $sessionDate <= $al['end_date']) {
                        $matchingLeave = $al;
                        break;
                    }
                }

                // Check existing record
                $stmtCheck->execute([
                    'slot_id' => $slotId,
                    'session_date' => $sessionDate,
                    'student_id' => $studentId
                ]);
                $existing = $stmtCheck->fetch(PDO::FETCH_ASSOC);

                $cleanDate = str_replace('-', '', $sessionDate);
                $recordId = "REC_{$slotId}_{$cleanDate}_{$studentId}";
                $markedAt = "{$sessionDate} {$startStr}:05";

                if ($matchingLeave !== null) {
                    // MUST be marked as 'Leave'
                    $status = 'Leave';
                    $remark = 'Approved Leave: ' . $matchingLeave['reason'];
                    if ($existing) {
                        if ($existing['status'] !== 'Leave') {
                            $stmtUpdate->execute([
                                'status' => $status,
                                'remark' => $remark,
                                'marked_at' => $markedAt,
                                'record_id' => $existing['record_id']
                            ]);
                            $recordsUpdated++;
                        }
                    } else {
                        $stmtInsert->execute([
                            'record_id' => $recordId,
                            'slot_id' => $slotId,
                            'session_date' => $sessionDate,
                            'student_id' => $studentId,
                            'status' => $status,
                            'marked_at' => $markedAt,
                            'remark' => $remark
                        ]);
                        $recordsCreated++;
                    }
                } else {
                    // No approved leave
                    if ($existing) {
                        // Already has a status (Present, Absent, Leave) -> preserve it!
                        continue;
                    }

                    // No record exists -> Mark with realistic attendance (85% Present, 15% Absent)
                    // Hash studentId, slotId, sessionDate for deterministic realistic distribution
                    $hashVal = crc32($studentId . $slotId . $sessionDate);
                    $mod100 = abs($hashVal % 100);

                    // For core student 2500001, give ~88% attendance
                    $isPresent = ($mod100 < 88);
                    $status = $isPresent ? 'Present' : 'Absent';
                    $remark = $isPresent ? 'Verified via Code' : 'Unexcused absence';
                    $markedTime = $isPresent ? $markedAt : null;

                    $stmtInsert->execute([
                        'record_id' => $recordId,
                        'slot_id' => $slotId,
                        'session_date' => $sessionDate,
                        'student_id' => $studentId,
                        'status' => $status,
                        'marked_at' => $markedTime,
                        'remark' => $remark
                    ]);
                    $recordsCreated++;
                }
            }
        }
    }

    $response["attendance_records_created"] = $recordsCreated;
    $response["attendance_records_updated"] = $recordsUpdated;
} catch (Exception $e) {
    $response["attendance_error"] = $e->getMessage();
}

// Return detailed JSON summary
echo json_encode($response, JSON_PRETTY_PRINT);

