<?php
require_once __DIR__ . '/../config/db.php';
date_default_timezone_set('Asia/Kuala_Lumpur');

if (!function_exists('getSlotStartAndEndTime')) {
    function getSlotStartAndEndTime($dateStr, $timeSlot) {
        $parts = preg_split('/[-–]/', $timeSlot);
        if (count($parts) < 2) {
            $clean = strtoupper(trim($timeSlot));
            $isPM = strpos($clean, 'PM') !== false;
            $isAM = strpos($clean, 'AM') !== false;
            $digits = preg_replace('/[^0-9:.]/', '', $clean);
            $h = 8; $m = 0;
            if (strpos($digits, ':') !== false || strpos($digits, '.') !== false) {
                $hParts = preg_split('/[:.]/', $digits);
                $h = (int) $hParts[0];
                $m = isset($hParts[1]) ? (int) $hParts[1] : 0;
            } else if (!empty($digits)) {
                $h = (int) $digits;
            }
            if ($isPM && $h < 12) $h += 12;
            else if ($isAM && $h == 12) $h = 0;
            $start = new DateTime("$dateStr " . sprintf('%02d:%02d:00', $h, $m));
            $end = clone $start;
            $end->modify("+2 hours");
            return [$start, $end];
        }

        $parsePart = function($str, $defaultPM = false) {
            $upper = strtoupper(trim($str));
            $isPM = strpos($upper, 'PM') !== false;
            $isAM = strpos($upper, 'AM') !== false;
            $digits = preg_replace('/[^0-9:.]/', '', $upper);
            $h = 0; $m = 0;
            if (strpos($digits, ':') !== false || strpos($digits, '.') !== false) {
                $hParts = preg_split('/[:.]/', $digits);
                $h = (int) $hParts[0];
                $m = isset($hParts[1]) ? (int) $hParts[1] : 0;
            } else {
                $h = (int) $digits;
            }
            if (!$isPM && !$isAM && $defaultPM && $h < 12) {
                $h += 12;
            } else if ($isPM && $h < 12) {
                $h += 12;
            } else if ($isAM && $h == 12) {
                $h = 0;
            }
            return sprintf('%02d:%02d:00', $h, $m);
        };

        $secondUpper = strtoupper(trim($parts[1]));
        $secondHasPM = strpos($secondUpper, 'PM') !== false;
        $firstHasAMPM = strpos(strtoupper($parts[0]), 'AM') !== false || strpos(strtoupper($parts[0]), 'PM') !== false;
        $defaultPMForFirst = (!$firstHasAMPM && $secondHasPM);

        $startTimeStr = $parsePart($parts[0], $defaultPMForFirst);
        $endTimeStr = $parsePart($parts[1]);

        $start = new DateTime("$dateStr $startTimeStr");
        $end = new DateTime("$dateStr $endTimeStr");
        return [$start, $end];
    }
}

$method = $_SERVER['REQUEST_METHOD'];
$action = isset($_GET['action']) ? $_GET['action'] : '';

// -------------------------------------------------------------
// GET REQUESTS
// -------------------------------------------------------------
if ($method === 'GET') {
    $student_id = $_GET['student_id'] ?? null;
    $application_id = $_GET['application_id'] ?? null;

    if ($application_id) {
        // Fetch single leave application
        try {
            $stmt = $conn->prepare("SELECT * FROM leave_applications WHERE application_id = :id");
            $stmt->execute(['id' => $application_id]);
            $application = $stmt->fetch();

            if ($application) {
                echo json_encode(["status" => "success", "data" => $application]);
            } else {
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Leave application not found"]);
            }
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    if ($student_id) {
        // Fetch all leave applications for this student
        try {
            $stmt = $conn->prepare("SELECT 
                application_id,
                student_id,
                student_name,
                start_date,
                end_date,
                reason_category,
                reason,
                status,
                supporting_document,
                document_data,
                admin_remarks,
                created_at,
                updated_at,
                DATEDIFF(end_date, start_date) + 1 AS days_count,
                DATE_FORMAT(start_date, '%d/%m/%Y') AS formatted_start,
                DATE_FORMAT(end_date, '%d/%m/%Y') AS formatted_end,
                DATE_FORMAT(created_at, '%d %b %Y, %h:%i %p') AS formatted_created
            FROM leave_applications 
            WHERE student_id = :student_id 
            ORDER BY created_at DESC");
            $stmt->execute(['student_id' => $student_id]);
            $applications = $stmt->fetchAll();

            echo json_encode([
                "status" => "success",
                "count" => count($applications),
                "data" => $applications
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // Default: fetch all applications (for admin/monitoring)
    try {
        $stmt = $conn->query("SELECT 
            application_id,
            student_id,
            student_name,
            start_date,
            end_date,
            reason_category,
            reason,
            status,
            supporting_document,
            admin_remarks,
            created_at,
            DATEDIFF(end_date, start_date) + 1 AS days_count,
            DATE_FORMAT(start_date, '%d/%m/%Y') AS formatted_start,
            DATE_FORMAT(end_date, '%d/%m/%Y') AS formatted_end
        FROM leave_applications 
        ORDER BY created_at DESC");
        $allApps = $stmt->fetchAll();
        echo json_encode(["status" => "success", "count" => count($allApps), "data" => $allApps]);
    } catch (PDOException $e) {
        http_response_code(500);
        echo json_encode(["status" => "error", "message" => $e->getMessage()]);
    }
    exit();
}

// -------------------------------------------------------------
// POST REQUESTS
// -------------------------------------------------------------
if ($method === 'POST') {
    $input = json_decode(file_get_contents('php://input'), true);
    if (!$input) {
        $input = $_POST;
    }

    $postAction = $input['action'] ?? ($action ?? 'apply');

    // 1. Apply for Leave
    if ($postAction === 'apply' || empty($postAction)) {
        $student_id = trim($input['student_id'] ?? '');
        $student_name = trim($input['student_name'] ?? '');
        $start_date = trim($input['start_date'] ?? '');
        $end_date = trim($input['end_date'] ?? '');
        $reason_category = trim($input['reason_category'] ?? 'Medical');
        $reason = trim($input['reason'] ?? '');
        $supporting_document = $input['supporting_document'] ?? null;
        $document_data = $input['document_data'] ?? null;

        if (empty($student_id) || empty($start_date) || empty($end_date) || empty($reason) || empty($supporting_document)) {
            http_response_code(400);
            echo json_encode([
                "status" => "error",
                "success" => false,
                "message" => "All fields are required, including the supporting document (Image or PDF)."
            ]);
            exit();
        }

        // Validate date order
        if ($end_date < $start_date) {
            http_response_code(400);
            echo json_encode([
                "status" => "error",
                "success" => false,
                "message" => "End date cannot be earlier than start date"
            ]);
            exit();
        }

        // Avoid duplicate/overlapping application (Pending or Approved)
        $overlapStmt = $conn->prepare("SELECT * FROM leave_applications 
            WHERE student_id = :student_id 
            AND status IN ('Pending', 'Approved') 
            AND start_date <= :end_date 
            AND end_date >= :start_date 
            LIMIT 1");
        $overlapStmt->execute([
            'student_id' => $student_id,
            'start_date' => $start_date,
            'end_date' => $end_date
        ]);
        $existingOverlap = $overlapStmt->fetch();

        if ($existingOverlap) {
            $existStart = date('d/m/Y', strtotime($existingOverlap['start_date']));
            $existEnd = date('d/m/Y', strtotime($existingOverlap['end_date']));
            $rangeStr = ($existStart === $existEnd) ? $existStart : "$existStart - $existEnd";
            http_response_code(400);
            echo json_encode([
                "status" => "error",
                "success" => false,
                "message" => "A leave application ({$existingOverlap['application_id']}) is already submitted for {$rangeStr} with status '{$existingOverlap['status']}'. Duplicate application is not allowed."
            ]);
            exit();
        }

        // Dynamically resolve student_id and name from users table
        $uStmt = $conn->prepare("SELECT user_id, name FROM users WHERE user_id = :uid OR email = :email OR email LIKE :email_prefix OR firebase_uid = :fuid LIMIT 1");
        $uStmt->execute([
            'uid' => $student_id,
            'email' => $student_id,
            'email_prefix' => $student_id . '@%',
            'fuid' => $student_id
        ]);
        $uRow = $uStmt->fetch();
        if ($uRow) {
            $student_id = $uRow['user_id'];
            if (empty($student_name)) {
                $student_name = $uRow['name'];
            }
        }
        if (empty($student_name)) {
            $student_name = 'Student ' . $student_id;
        }

        try {
            // Generate Application ID: LEAVE_{student_id}_{YYYYMMDD_His}_00001
            // Determine sequential number for this student
            $seqStmt = $conn->prepare("SELECT application_id FROM leave_applications WHERE student_id = :student_id");
            $seqStmt->execute(['student_id' => $student_id]);
            $existingApps = $seqStmt->fetchAll(PDO::FETCH_COLUMN);

            $maxSeq = 0;
            foreach ($existingApps as $appId) {
                $parts = explode('_', $appId);
                if (count($parts) >= 4) {
                    $lastPart = end($parts);
                    if (is_numeric($lastPart)) {
                        $num = intval($lastPart);
                        if ($num > $maxSeq) {
                            $maxSeq = $num;
                        }
                    }
                }
            }
            $nextSeq = $maxSeq + 1;
            $seqStr = str_pad($nextSeq, 5, '0', STR_PAD_LEFT);
            $cleanDate = date('Ymd_His');
            $application_id = "LEAVE_{$student_id}_{$cleanDate}_{$seqStr}";

            // Safety duplicate check
            while (true) {
                $dupCheck = $conn->prepare("SELECT COUNT(*) FROM leave_applications WHERE application_id = :aid");
                $dupCheck->execute(['aid' => $application_id]);
                if ($dupCheck->fetchColumn() == 0) {
                    break;
                }
                $nextSeq++;
                $seqStr = str_pad($nextSeq, 5, '0', STR_PAD_LEFT);
                $application_id = "LEAVE_{$student_id}_{$cleanDate}_{$seqStr}";
            }

            $stmt = $conn->prepare("INSERT INTO leave_applications (
                application_id,
                student_id,
                student_name,
                start_date,
                end_date,
                reason_category,
                reason,
                status,
                supporting_document,
                document_data,
                created_at,
                updated_at
            ) VALUES (
                :application_id,
                :student_id,
                :student_name,
                :start_date,
                :end_date,
                :reason_category,
                :reason,
                'Pending',
                :supporting_document,
                :document_data,
                NOW(),
                NOW()
            )");

            $stmt->execute([
                'application_id' => $application_id,
                'student_id' => $student_id,
                'student_name' => $student_name,
                'start_date' => $start_date,
                'end_date' => $end_date,
                'reason_category' => $reason_category,
                'reason' => $reason,
                'supporting_document' => $supporting_document,
                'document_data' => $document_data,
            ]);

            echo json_encode([
                "status" => "success",
                "success" => true,
                "message" => "Leave application submitted successfully. Status is Pending admin approval.",
                "application_id" => $application_id,
                "data" => [
                    "application_id" => $application_id,
                    "student_id" => $student_id,
                    "start_date" => $start_date,
                    "end_date" => $end_date,
                    "reason" => $reason,
                    "status" => "Pending"
                ]
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 2. Update Application Status (Approve / Reject)
    if ($postAction === 'update_status') {
        $application_id = trim($input['application_id'] ?? '');
        $new_status = trim($input['status'] ?? 'Approved'); // 'Approved' or 'Rejected'
        $admin_remarks = trim($input['admin_remarks'] ?? '');

        if (empty($application_id)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing application_id"]);
            exit();
        }

        try {
            // Fetch application details first
            $checkStmt = $conn->prepare("SELECT * FROM leave_applications WHERE application_id = :id");
            $checkStmt->execute(['id' => $application_id]);
            $leaveApp = $checkStmt->fetch();

            if (!$leaveApp) {
                http_response_code(404);
                echo json_encode(["status" => "error", "message" => "Leave application not found"]);
                exit();
            }

            // Update status
            $stmt = $conn->prepare("UPDATE leave_applications SET 
                status = :status, 
                admin_remarks = :admin_remarks,
                updated_at = NOW() 
                WHERE application_id = :id");
            $stmt->execute([
                'status' => $new_status,
                'admin_remarks' => $admin_remarks ?: ($new_status === 'Approved' ? 'Approved by Admin' : 'Rejected'),
                'id' => $application_id
            ]);

            // If Approved, automatically propagate Leave status and reason as remark to student_attendance_records
            if ($new_status === 'Approved') {
                $student_id = $leaveApp['student_id'];
                $start_date = $leaveApp['start_date'];
                $end_date = $leaveApp['end_date'];
                $leave_reason = $leaveApp['reason'];

                // Find enrolled slots for this student
                $slotStmt = $conn->prepare("SELECT ts.slot_id, ts.day_of_week, ts.time_slot 
                    FROM student_timetable_enrolments ste 
                    INNER JOIN timetable_slots ts ON ste.slot_id = ts.slot_id 
                    WHERE ste.student_user_id = :student_id");
                $slotStmt->execute(['student_id' => $student_id]);
                $enrolledSlots = $slotStmt->fetchAll();

                $dayMap = [
                    'Monday' => 1,
                    'Tuesday' => 2,
                    'Wednesday' => 3,
                    'Thursday' => 4,
                    'Friday' => 5,
                    'Saturday' => 6,
                    'Sunday' => 7
                ];
                $semester_start = new DateTime('2026-11-02 00:00:00');

                // For each slot, determine dates between start_date and end_date
                foreach ($enrolledSlots as $es) {
                    $slotId = $es['slot_id'];
                    $dayNum = $dayMap[$es['day_of_week']] ?? 1;

                    for ($w = 1; $w <= 7; $w++) {
                        $slotDate = clone $semester_start;
                        $daysOffset = ($w - 1) * 7 + ($dayNum - 1);
                        $slotDate->modify("+{$daysOffset} days");
                        $sessionDateStr = $slotDate->format('Y-m-d');

                        if ($sessionDateStr >= $start_date && $sessionDateStr <= $end_date) {
                            [$slotStartTime, $slotEndTime] = getSlotStartAndEndTime($sessionDateStr, $es['time_slot']);
                            // Leave application attendance record ONLY shows/propagates after the specific class ends!
                            if ($now >= $slotEndTime) {
                                $cleanDateStr = str_replace('-', '', $sessionDateStr);
                                $recordId = "REC_{$slotId}_{$cleanDateStr}_{$student_id}";

                                // Insert or update attendance record to Leave with remark
                                $upsertStmt = $conn->prepare("INSERT INTO student_attendance_records (
                                    record_id,
                                    slot_id,
                                    session_date,
                                    student_user_id,
                                    status,
                                    remark,
                                    marked_at
                                ) VALUES (
                                    :record_id,
                                    :slot_id,
                                    :session_date,
                                    :student_user_id,
                                    'Leave',
                                    :remark,
                                    NOW()
                                ) ON DUPLICATE KEY UPDATE 
                                    status = 'Leave',
                                    remark = VALUES(remark),
                                    marked_at = IF(status = 'Absent', NOW(), marked_at)");

                                $upsertStmt->execute([
                                    'record_id' => $recordId,
                                    'slot_id' => $slotId,
                                    'session_date' => $sessionDateStr,
                                    'student_user_id' => $student_id,
                                    'remark' => $leave_reason
                                ]);
                            }
                        }
                    }
                }
            }

            echo json_encode([
                "status" => "success",
                "success" => true,
                "message" => "Leave application status updated to {$new_status}",
                "application_id" => $application_id,
                "new_status" => $new_status
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 3. Cancel Leave Application (if Pending)
    if ($postAction === 'cancel') {
        $application_id = trim($input['application_id'] ?? '');
        $student_id = trim($input['student_id'] ?? '');

        if (empty($application_id)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing application_id"]);
            exit();
        }

        try {
            $stmt = $conn->prepare("DELETE FROM leave_applications WHERE application_id = :id AND (student_id = :sid OR :sid = '') AND status = 'Pending'");
            $stmt->execute(['id' => $application_id, 'sid' => $student_id]);

            if ($stmt->rowCount() > 0) {
                echo json_encode(["status" => "success", "success" => true, "message" => "Leave application cancelled successfully"]);
            } else {
                echo json_encode(["status" => "error", "success" => false, "message" => "Application could not be cancelled (must be Pending)"]);
            }
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    http_response_code(400);
    echo json_encode(["status" => "error", "message" => "Invalid action"]);
    exit();
}

