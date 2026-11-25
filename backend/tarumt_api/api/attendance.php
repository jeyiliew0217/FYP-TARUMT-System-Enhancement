<?php
require_once __DIR__ . '/../config/db.php';
date_default_timezone_set('Asia/Kuala_Lumpur');

if (!function_exists('attendance_ip_in_cidr')) {
    function attendance_ip_in_cidr($ip, $cidr) {
        if (strpos($cidr, '/') === false) return $ip === $cidr;
        list($subnet, $bits) = explode('/', $cidr, 2);
        $ipBin = @inet_pton($ip);
        $subBin = @inet_pton($subnet);
        if ($ipBin === false || $subBin === false || strlen($ipBin) !== strlen($subBin)) return false;
        $bits = (int)$bits;
        $bytes = intdiv($bits, 8);
        if ($bytes > 0 && substr($ipBin, 0, $bytes) !== substr($subBin, 0, $bytes)) return false;
        $rem = $bits % 8;
        if ($rem === 0) return true;
        $mask = (0xFF << (8 - $rem)) & 0xFF;
        return (ord($ipBin[$bytes]) & $mask) === (ord($subBin[$bytes]) & $mask);
    }
}

// Auto-expire any attendance sessions whose 15-minute validity window has elapsed
try {
    $conn->exec("UPDATE attendance_sessions SET status = 'expired' WHERE status = 'active' AND expires_at <= NOW()");
} catch (Exception $e) {
}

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
            if (!$isPM && !$isAM && $h >= 1 && $h <= 7) {
                // In university schedules, classes at 1:00-7:00 without AM/PM are PM (13:00-19:00)
                $h += 12;
            } else if (!$isPM && !$isAM && $defaultPM && $h < 12) {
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

if (!function_exists('getSlotDurationHours')) {
    function getSlotDurationHours($timeSlot) {
        if (empty($timeSlot)) return 1.0;
        [$start, $end] = getSlotStartAndEndTime('2026-01-01', $timeSlot);
        $diffSec = $end->getTimestamp() - $start->getTimestamp();
        $hours = $diffSec / 3600.0;
        return $hours > 0 ? $hours : 1.0;
    }
}

if (!function_exists('format12HourRange')) {
    function format12HourRange($timeSlot) {
        if (empty($timeSlot)) return '';
        $clean = trim($timeSlot);
        if (strpos($clean, 'AM') !== false || strpos($clean, 'PM') !== false) {
            return str_replace(' ', '', $clean);
        }
        [$start, $end] = getSlotStartAndEndTime('2026-01-01', $timeSlot);
        $fmtH = function(DateTime $dt) {
            $h = (int)$dt->format('g');
            $m = (int)$dt->format('i');
            $ampm = $dt->format('A');
            return $m === 0 ? "{$h}{$ampm}" : sprintf("%d.%02d%s", $h, $m, $ampm);
        };
        return $fmtH($start) . '-' . $fmtH($end);
    }
}

if (!function_exists('autoMarkEndedClassesAbsent')) {
    function autoMarkEndedClassesAbsent($conn, $targetStudentId = null, $targetSlotId = null, $targetSessionDate = null) {
        if (!$conn) return;
        try {
            $now = new DateTime();
            $currentDateStr = $now->format('Y-m-d');
            $semester_start = new DateTime('2026-11-02 00:00:00');
            $dayMap = ['Monday'=>1,'Tuesday'=>2,'Wednesday'=>3,'Thursday'=>4,'Friday'=>5,'Saturday'=>6,'Sunday'=>7];

            // 1. Fetch slots and enrolments
            $sql = "SELECT ts.slot_id, ts.day_of_week, ts.time_slot, ts.course_code, ste.student_user_id
                    FROM timetable_slots ts
                    INNER JOIN student_timetable_enrolments ste ON ts.slot_id = ste.slot_id
                    WHERE 1=1";
            $params = [];
            if ($targetStudentId !== null && !empty($targetStudentId)) {
                $sql .= " AND ste.student_user_id = :sid";
                $params['sid'] = $targetStudentId;
            }
            if ($targetSlotId !== null && !empty($targetSlotId)) {
                $sql .= " AND ts.slot_id = :slot_id";
                $params['slot_id'] = $targetSlotId;
            }

            $stmt = $conn->prepare($sql);
            $stmt->execute($params);
            $enrolments = $stmt->fetchAll(PDO::FETCH_ASSOC);
            if (empty($enrolments)) return;

            // 2. Fetch approved replacement requests
            $repSql = "SELECT slot_id, original_date, replacement_date, replacement_time, reason 
                       FROM replacement_class_requests 
                       WHERE status = 'Approved'";
            $repStmt = $conn->query($repSql);
            $replacements = $repStmt ? $repStmt->fetchAll(PDO::FETCH_ASSOC) : [];

            $replacedMap = [];
            $repBySlot = [];
            foreach ($replacements as $r) {
                $k = $r['slot_id'] . '_' . $r['original_date'];
                $replacedMap[$k] = $r;
                $repBySlot[$r['slot_id']][] = $r;
            }

            // 3. Prepare queries to check / insert records
            $checkAtt = $conn->prepare("SELECT record_id, status FROM student_attendance_records WHERE slot_id = :slot_id AND session_date = :sdate AND student_user_id = :sid");
            $checkLeave = $conn->prepare("SELECT reason FROM leave_applications WHERE student_id = :sid AND status = 'Approved' AND :sdate BETWEEN start_date AND end_date LIMIT 1");
            
            $insertAbsent = $conn->prepare("INSERT INTO student_attendance_records 
                (record_id, slot_id, session_date, student_user_id, code_used, status, marked_at, remark)
                VALUES (:rec_id, :slot_id, :sdate, :sid, 'AUTO_EXPIRED', 'Absent', NULL, 'Unexcused absence')
                ON DUPLICATE KEY UPDATE 
                    status = IF(status = 'Present' OR status = 'Leave', status, 'Absent'),
                    remark = IF(status = 'Present' OR status = 'Leave', remark, 'Unexcused absence')");

            $insertLeave = $conn->prepare("INSERT INTO student_attendance_records 
                (record_id, slot_id, session_date, student_user_id, code_used, status, marked_at, remark)
                VALUES (:rec_id, :slot_id, :sdate, :sid, 'SYSTEM', 'Leave', NULL, :remark)
                ON DUPLICATE KEY UPDATE 
                    status = IF(status = 'Present', status, 'Leave'),
                    remark = IF(status = 'Present', remark, :remark_upd)");

            // 4. Process regular slots
            foreach ($enrolments as $e) {
                $slotId = $e['slot_id'];
                $studentId = $e['student_user_id'];
                $timeSlot = $e['time_slot'];
                $dayNum = $dayMap[$e['day_of_week']] ?? 1;

                for ($w = 1; $w <= 7; $w++) {
                    $slotDate = clone $semester_start;
                    $daysOffset = ($w - 1) * 7 + ($dayNum - 1);
                    $slotDate->modify("+{$daysOffset} days");
                    $sessionDate = $slotDate->format('Y-m-d');

                    if ($targetSessionDate !== null && $sessionDate !== $targetSessionDate) {
                        continue;
                    }

                    // If session date is after current date, skip
                    if ($sessionDate > $currentDateStr) {
                        continue;
                    }

                    // If replaced by approved replacement class, skip original slot
                    if (isset($replacedMap[$slotId . '_' . $sessionDate])) {
                        continue;
                    }

                    [$slotStartTime, $slotEndTime] = getSlotStartAndEndTime($sessionDate, $timeSlot);
                    if ($now < $slotEndTime) {
                        // Class has not ended yet
                        continue;
                    }

                    // Class has ended! Check existing record
                    $checkAtt->execute(['slot_id' => $slotId, 'sdate' => $sessionDate, 'sid' => $studentId]);
                    $existing = $checkAtt->fetch();
                    if ($existing && ($existing['status'] === 'Present' || $existing['status'] === 'Leave' || $existing['status'] === 'Absent')) {
                        continue;
                    }

                    // Check approved leave
                    $checkLeave->execute(['sid' => $studentId, 'sdate' => $sessionDate]);
                    $leaveRow = $checkLeave->fetch();

                    $cleanDate = str_replace('-', '', $sessionDate);
                    $recId = "REC_{$slotId}_{$cleanDate}_{$studentId}";

                    if ($leaveRow) {
                        $insertLeave->execute([
                            'rec_id' => $recId,
                            'slot_id' => $slotId,
                            'sdate' => $sessionDate,
                            'sid' => $studentId,
                            'remark' => $leaveRow['reason'],
                            'remark_upd' => $leaveRow['reason']
                        ]);
                    } else {
                        $insertAbsent->execute([
                            'rec_id' => $recId,
                            'slot_id' => $slotId,
                            'sdate' => $sessionDate,
                            'sid' => $studentId
                        ]);
                    }
                }

                // 5. Check approved replacement classes for this slot
                if (isset($repBySlot[$slotId])) {
                    foreach ($repBySlot[$slotId] as $rep) {
                        $repDate = $rep['replacement_date'];
                        if ($targetSessionDate !== null && $repDate !== $targetSessionDate) {
                            continue;
                        }
                        if ($repDate > $currentDateStr) {
                            continue;
                        }
                        [$rStartTime, $rEndTime] = getSlotStartAndEndTime($repDate, $rep['replacement_time']);
                        if ($now < $rEndTime) {
                            continue;
                        }

                        // Replacement class has ended!
                        $checkAtt->execute(['slot_id' => $slotId, 'sdate' => $repDate, 'sid' => $studentId]);
                        $existing = $checkAtt->fetch();
                        if ($existing && ($existing['status'] === 'Present' || $existing['status'] === 'Leave' || $existing['status'] === 'Absent')) {
                            continue;
                        }

                        $checkLeave->execute(['sid' => $studentId, 'sdate' => $repDate]);
                        $leaveRow = $checkLeave->fetch();

                        $cleanDate = str_replace('-', '', $repDate);
                        $recId = "REC_{$slotId}_{$cleanDate}_{$studentId}";

                        if ($leaveRow) {
                            $insertLeave->execute([
                                'rec_id' => $recId,
                                'slot_id' => $slotId,
                                'sdate' => $repDate,
                                'sid' => $studentId,
                                'remark' => $leaveRow['reason'],
                                'remark_upd' => $leaveRow['reason']
                            ]);
                        } else {
                            $insertAbsent->execute([
                                'rec_id' => $recId,
                                'slot_id' => $slotId,
                                'sdate' => $repDate,
                                'sid' => $studentId
                            ]);
                        }
                    }
                }
            }
        } catch (Exception $ex) {
            error_log("autoMarkEndedClassesAbsent error: " . $ex->getMessage());
        }
    }
}


$method = $_SERVER['REQUEST_METHOD'];
$action = isset($_GET['action']) ? $_GET['action'] : (isset($_POST['action']) ? $_POST['action'] : '');

// -------------------------------------------------------------
// GET REQUESTS
// -------------------------------------------------------------
if ($method === 'GET') {
    // 1. Get current active attendance code for a class session
    if ($action === 'get_active_code') {
        $slot_id = $_GET['slot_id'] ?? null;
        $session_date = $_GET['session_date'] ?? date('Y-m-d');

        if (!$slot_id) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing slot_id"]);
            exit();
        }

        try {
            $stmt = $conn->prepare("SELECT 
                session_id, 
                slot_id, 
                attendance_code, 
                created_at, 
                expires_at,
                TIMESTAMPDIFF(SECOND, NOW(), expires_at) AS remaining_seconds,
                IF(expires_at > NOW(), 'active', 'expired') AS computed_status
            FROM attendance_sessions 
            WHERE slot_id = :slot_id AND session_date = :session_date AND status = 'active' AND expires_at > NOW()
            ORDER BY created_at DESC LIMIT 1");

            $stmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
            $activeSession = $stmt->fetch();

            // Count total rounds generated today for this session
            $roundStmt = $conn->prepare("SELECT COUNT(*) FROM attendance_sessions WHERE slot_id = :slot_id AND session_date = :session_date");
            $roundStmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
            $totalRounds = (int) $roundStmt->fetchColumn();

            // Fetch all codes generated today for this session (for history/expired list)
            $historyStmt = $conn->prepare("SELECT 
                session_id, 
                slot_id, 
                attendance_code, 
                created_at, 
                expires_at,
                status,
                IF(expires_at > NOW(), 'active', 'expired') AS computed_status,
                DATE_FORMAT(created_at, '%h:%i %p') AS formatted_created,
                DATE_FORMAT(expires_at, '%h:%i %p') AS formatted_expires
            FROM attendance_sessions 
            WHERE slot_id = :slot_id AND session_date = :session_date 
            ORDER BY created_at ASC");
            $historyStmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
            $allSessions = $historyStmt->fetchAll();

            $allCodesList = [];
            $round = 1;
            foreach ($allSessions as $s) {
                $isExp = ($s['computed_status'] === 'expired' || $s['status'] === 'expired');
                $allCodesList[] = [
                    'session_id' => $s['session_id'],
                    'code' => $s['attendance_code'],
                    'round_number' => $round++,
                    'is_expired' => $isExp,
                    'created_at' => $s['created_at'],
                    'expires_at' => $s['expires_at'],
                    'formatted_created' => $s['formatted_created'],
                    'formatted_expires' => $s['formatted_expires'],
                ];
            }

            if ($activeSession) {
                echo json_encode([
                    "status" => "success",
                    "has_active_code" => true,
                    "round_number" => $totalRounds,
                    "data" => $activeSession,
                    "all_codes" => $allCodesList
                ]);
            } else {
                // Check if an earlier code existed and expired
                $prevStmt = $conn->prepare("SELECT 
                    session_id, 
                    slot_id, 
                    attendance_code, 
                    created_at, 
                    expires_at,
                    'expired' AS computed_status,
                    0 AS remaining_seconds
                FROM attendance_sessions 
                WHERE slot_id = :slot_id AND session_date = :session_date 
                ORDER BY created_at DESC LIMIT 1");
                $prevStmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
                $prevSession = $prevStmt->fetch();

                echo json_encode([
                    "status" => "success",
                    "has_active_code" => false,
                    "code_expired" => $prevSession ? true : false,
                    "can_generate_next" => true,
                    "last_code" => $prevSession ? $prevSession['attendance_code'] : null,
                    "round_number" => $totalRounds,
                    "all_codes" => $allCodesList,
                    "message" => $prevSession
                        ? "Previous attendance code has expired (15 minutes elapsed). Lecturer can generate the next attendance code."
                        : "No active code currently running. Staff can generate a new 6-digit code."
                ]);
            }
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 2. Get student's attendance history (includes both Present and Absent for all classes that have passed)
    if ($action === 'get_student_records') {
        $student_id = $_GET['student_id'] ?? null;
        autoMarkEndedClassesAbsent($conn, $student_id);
        if (!$student_id) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing student_id"]);
            exit();
        }

        try {
            $semester_start = new DateTime('2026-11-02 00:00:00');
            $now = new DateTime();
            $dayMap = [
                'Monday' => 1,
                'Tuesday' => 2,
                'Wednesday' => 3,
                'Thursday' => 4,
                'Friday' => 5,
                'Saturday' => 6,
                'Sunday' => 7
            ];

            // 1. Get all enrolled slots for the student
            $slotStmt = $conn->prepare("SELECT 
                ts.slot_id,
                ts.course_code,
                ts.subject,
                ts.class_group,
                ts.room,
                ts.type,
                ts.day_of_week,
                ts.time_slot,
                u.name AS lecturer_name
            FROM student_timetable_enrolments ste
            INNER JOIN timetable_slots ts ON ste.slot_id = ts.slot_id
            LEFT JOIN users u ON ts.staff_user_id = u.user_id
            WHERE ste.student_user_id = :student_id");
            $slotStmt->execute(['student_id' => $student_id]);
            $slots = $slotStmt->fetchAll();

            // 2. Get marked attendance records for this student
            $attStmt = $conn->prepare("SELECT 
                sar.record_id,
                sar.slot_id,
                sar.session_date,
                sar.status,
                sar.marked_at,
                sar.remark,
                DATE_FORMAT(sar.marked_at, '%h:%i %p') AS formatted_time
            FROM student_attendance_records sar
            WHERE sar.student_user_id = :student_id");
            $attStmt->execute(['student_id' => $student_id]);
            $markedRecords = $attStmt->fetchAll();

            $markedMap = [];
            foreach ($markedRecords as $mr) {
                $key = $mr['slot_id'] . '_' . $mr['session_date'];
                $markedMap[$key] = $mr;
            }

            // 2.5 Get approved leave applications for this student
            $leaveStmt = $conn->prepare("SELECT start_date, end_date, reason 
                FROM leave_applications 
                WHERE student_id = :student_id AND status = 'Approved'");
            $leaveStmt->execute(['student_id' => $student_id]);
            $approvedLeaves = $leaveStmt->fetchAll();

            // 2.6 Get approved replacement class requests for this student's courses
            $repStmt = $conn->prepare("SELECT 
                rcr.request_id,
                rcr.slot_id,
                rcr.week_number,
                rcr.course_code,
                rcr.course_name,
                rcr.original_date,
                rcr.original_time,
                rcr.replacement_date,
                rcr.replacement_time,
                rcr.venue,
                rcr.reason,
                rcr.status,
                ts.class_group,
                ts.type,
                u.name AS lecturer_name
            FROM replacement_class_requests rcr
            INNER JOIN timetable_slots ts ON rcr.slot_id = ts.slot_id
            LEFT JOIN users u ON ts.staff_user_id = u.user_id
            WHERE rcr.status = 'Approved' 
              AND rcr.slot_id IN (SELECT slot_id FROM student_timetable_enrolments WHERE student_user_id = :student_id)");
            $repStmt->execute(['student_id' => $student_id]);
            $approvedReplacements = $repStmt->fetchAll();

            $replacedMap = [];
            foreach ($approvedReplacements as $rep) {
                $key = $rep['slot_id'] . '_' . $rep['original_date'];
                $replacedMap[$key] = $rep;
            }

            $history = [];
            $processedKeys = [];

            foreach ($slots as $slot) {
                $slotId = $slot['slot_id'];
                $dayName = $slot['day_of_week'];
                $timeSlot = $slot['time_slot'];
                $dayNum = $dayMap[$dayName] ?? 1;

                for ($w = 1; $w <= 7; $w++) {
                    $slotDate = clone $semester_start;
                    $daysOffset = ($w - 1) * 7 + ($dayNum - 1);
                    $slotDate->modify("+{$daysOffset} days");
                    $sessionDate = $slotDate->format('Y-m-d');
                    $key = $slotId . '_' . $sessionDate;

                    // If this original slot was replaced by an approved replacement class, NEVER show original class!
                    if (isset($replacedMap[$key])) {
                        continue;
                    }

                    [$slotStartTime, $slotEndTime] = getSlotStartAndEndTime($sessionDate, $timeSlot);
                    $hasMarked = isset($markedMap[$key]);

                    // Check if student has approved leave covering this class date
                    $matchingLeave = null;
                    foreach ($approvedLeaves as $al) {
                        if ($sessionDate >= $al['start_date'] && $sessionDate <= $al['end_date']) {
                            $matchingLeave = $al;
                            break;
                        }
                    }

                    // Approved leave application attendance record ONLY shows after the specific class ends!
                    if ($matchingLeave !== null) {
                        if ($now >= $slotEndTime) {
                            $status = 'Leave';
                            $remark = $matchingLeave['reason'];
                            $formattedTime = $hasMarked ? $markedMap[$key]['formatted_time'] : $timeSlot;
                        } else {
                            // Class has not ended yet: do NOT show in history!
                            continue;
                        }
                    } else if ($hasMarked) {
                        if ($markedMap[$key]['status'] === 'Leave' && $now < $slotEndTime) {
                            continue;
                        }
                        $status = $markedMap[$key]['status'];
                        $remark = $markedMap[$key]['remark'] ?? '';
                        $formattedTime = $markedMap[$key]['formatted_time'];
                    } else if ($now >= $slotEndTime) {
                        $status = 'Absent';
                        $remark = '';
                        $formattedTime = $timeSlot;
                    } else {
                        // Future regular class: do not show in history
                        continue;
                    }

                    $classTimeDisplay = format12HourRange($timeSlot);
                    $processedKeys[$key] = true;
                    $history[] = [
                        'record_id' => $hasMarked ? $markedMap[$key]['record_id'] : null,
                        'slot_id' => $slotId,
                        'session_date' => $sessionDate,
                        'session_datetime' => $slotStartTime->format('Y-m-d H:i:s'),
                        'status' => $status,
                        'remark' => $remark,
                        'marked_at' => $hasMarked ? $markedMap[$key]['marked_at'] : null,
                        'formatted_time' => $classTimeDisplay,
                        'time_slot' => $timeSlot,
                        'course_code' => $slot['course_code'],
                        'subject' => $slot['subject'],
                        'class_group' => $slot['class_group'],
                        'room' => $slot['room'],
                        'type' => $slot['type'],
                        'lecturer_name' => $slot['lecturer_name'] ?? 'Lecturer',
                        'is_replacement' => false,
                        'week_number' => $w,
                    ];
                }
            }

            // 2.7 Include approved replacement classes in Student Overall Attendance History
            foreach ($approvedReplacements as $rep) {
                $repDateStr = $rep['replacement_date'];
                $repKey = $rep['slot_id'] . '_' . $repDateStr;
                $processedKeys[$repKey] = true;

                [$repStartTime, $repEndTime] = getSlotStartAndEndTime($repDateStr, $rep['replacement_time']);
                $hasMarked = isset($markedMap[$repKey]);

                // Check approved leave covering replacement date
                $matchingLeave = null;
                foreach ($approvedLeaves as $al) {
                    if ($repDateStr >= $al['start_date'] && $repDateStr <= $al['end_date']) {
                        $matchingLeave = $al;
                        break;
                    }
                }

                $origDateFormatted = date('d/m/Y', strtotime($rep['original_date']));
                $repNote = "Replacement for {$origDateFormatted} (Week {$rep['week_number']})" . ($rep['reason'] ? " - {$rep['reason']}" : "");

                if ($matchingLeave !== null) {
                    if ($now >= $repEndTime) {
                        $status = 'Leave';
                        $remark = $matchingLeave['reason'] . " ($repNote)";
                    } else {
                        $status = 'Scheduled';
                        $remark = $repNote;
                    }
                    $formattedTime = $hasMarked ? $markedMap[$repKey]['formatted_time'] : $rep['replacement_time'];
                } else if ($hasMarked) {
                    $status = $markedMap[$repKey]['status'];
                    $remark = ($markedMap[$repKey]['remark'] ?? '') . " ($repNote)";
                    $formattedTime = $markedMap[$repKey]['formatted_time'];
                } else if ($now >= $repEndTime) {
                    $status = 'Absent';
                    $remark = $repNote;
                    $formattedTime = $rep['replacement_time'];
                } else {
                    $status = 'Scheduled';
                    $remark = $repNote;
                    $formattedTime = $rep['replacement_time'];
                }

                $history[] = [
                    'record_id' => $hasMarked ? $markedMap[$repKey]['record_id'] : null,
                    'slot_id' => $rep['slot_id'],
                    'session_date' => $repDateStr,
                    'session_datetime' => $repStartTime->format('Y-m-d H:i:s'),
                    'status' => $status,
                    'remark' => $remark,
                    'marked_at' => $hasMarked ? $markedMap[$repKey]['marked_at'] : null,
                    'formatted_time' => format12HourRange($rep['replacement_time']),
                    'time_slot' => $rep['replacement_time'],
                    'course_code' => $rep['course_code'],
                    'subject' => $rep['course_name'],
                    'class_group' => $rep['class_group'],
                    'room' => $rep['venue'],
                    'type' => 'Replacement (' . ($rep['type'] ?? 'Lecture') . ')',
                    'is_replacement' => true,
                    'replacement_id' => $rep['request_id'],
                    'week_number' => $rep['week_number'],
                    'lecturer_name' => $rep['lecturer_name'] ?? 'Lecturer',
                ];
            }

            // Include any marked records outside standard slots
            foreach ($markedRecords as $mr) {
                $key = $mr['slot_id'] . '_' . $mr['session_date'];
                if (!isset($processedKeys[$key])) {
                    if (isset($replacedMap[$key])) {
                        continue;
                    }
                    [$mrStartTime, $mrEndTime] = getSlotStartAndEndTime($mr['session_date'], $mr['formatted_time'] ?? '08:00 - 10:00');
                    if ($mr['status'] === 'Leave' && $now < $mrEndTime) {
                        continue;
                    }
                    foreach ($slots as $slot) {
                        if ($slot['slot_id'] === $mr['slot_id']) {
                            $history[] = [
                                'record_id' => $mr['record_id'],
                                'slot_id' => $mr['slot_id'],
                                'session_date' => $mr['session_date'],
                                'session_datetime' => $mr['session_date'] . ' 00:00:00',
                                'status' => $mr['status'],
                                'remark' => $mr['remark'] ?? '',
                                'marked_at' => $mr['marked_at'],
                                'formatted_time' => format12HourRange($slot['time_slot']),
                                'time_slot' => $slot['time_slot'],
                                'course_code' => $slot['course_code'],
                                'subject' => $slot['subject'],
                                'class_group' => $slot['class_group'],
                                'room' => $slot['room'],
                                'type' => $slot['type'],
                                'lecturer_name' => $slot['lecturer_name'] ?? 'Lecturer',
                            ];
                            break;
                        }
                    }
                }
            }

            // Sort descending by session_datetime
            usort($history, function ($a, $b) {
                return strcmp($b['session_datetime'], $a['session_datetime']);
            });

            echo json_encode([
                "status" => "success",
                "count" => count($history),
                "data" => $history
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 2b. Get student's enrolled courses and attendance percentages from DB
    if ($action === 'get_student_summary') {
        $student_id = $_GET['student_id'] ?? null;
        autoMarkEndedClassesAbsent($conn, $student_id);
        if (!$student_id) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing student_id"]);
            exit();
        }

        try {
            // Strictly fetch only courses that the student is enrolled in for this semester
            $stmt = $conn->prepare("SELECT 
                ts.course_code,
                ts.subject
            FROM student_timetable_enrolments ste
            INNER JOIN timetable_slots ts ON ste.slot_id = ts.slot_id
            WHERE ste.student_user_id = :student_id
            GROUP BY ts.course_code, ts.subject
            ORDER BY ts.course_code ASC");
            $stmt->execute(['student_id' => $student_id]);
            $courses = $stmt->fetchAll();

            $semester_start = new DateTime('2026-11-02 00:00:00');
            $now = new DateTime();
            $dayMap = [
                'Monday' => 1,
                'Tuesday' => 2,
                'Wednesday' => 3,
                'Thursday' => 4,
                'Friday' => 5,
                'Saturday' => 6,
                'Sunday' => 7
            ];

            $summary = [];
            foreach ($courses as $c) {
                $code = $c['course_code'];

                // Get all enrolled slots for this student in this course
                $slotStmt = $conn->prepare("SELECT ts.slot_id, ts.day_of_week, ts.time_slot
                    FROM student_timetable_enrolments ste
                    INNER JOIN timetable_slots ts ON ste.slot_id = ts.slot_id
                    WHERE ste.student_user_id = :student_id AND ts.course_code = :course_code");
                $slotStmt->execute(['student_id' => $student_id, 'course_code' => $code]);
                $slots = $slotStmt->fetchAll();

                // Get approved replacement classes for this course
                $repStmt = $conn->prepare("SELECT 
                    rcr.request_id,
                    rcr.slot_id,
                    rcr.original_date,
                    rcr.replacement_date,
                    rcr.replacement_time
                FROM replacement_class_requests rcr
                WHERE rcr.status = 'Approved' 
                  AND rcr.course_code = :course_code
                  AND rcr.slot_id IN (SELECT slot_id FROM student_timetable_enrolments WHERE student_user_id = :student_id)");
                $repStmt->execute(['student_id' => $student_id, 'course_code' => $code]);
                $repsForCourse = $repStmt->fetchAll();

                $courseReplacedMap = [];
                foreach ($repsForCourse as $rf) {
                    $courseReplacedMap[$rf['slot_id'] . '_' . $rf['original_date']] = $rf;
                }

                // Fetch student marked records for this course
                $stMarkedStmt = $conn->prepare("SELECT sar.record_id, sar.slot_id, sar.session_date, sar.status, sar.remark 
                    FROM student_attendance_records sar 
                    INNER JOIN timetable_slots ts ON sar.slot_id = ts.slot_id 
                    WHERE sar.student_user_id = :student_id AND ts.course_code = :course_code");
                $stMarkedStmt->execute(['student_id' => $student_id, 'course_code' => $code]);
                $stMarkedRows = $stMarkedStmt->fetchAll();
                $stMarkedMap = [];
                foreach ($stMarkedRows as $row) {
                    $stMarkedMap[$row['slot_id'] . '_' . $row['session_date']] = $row;
                }

                // Fetch approved leaves for this student
                $stLeaveStmt = $conn->prepare("SELECT start_date, end_date, reason FROM leave_applications WHERE student_id = :student_id AND status = 'Approved'");
                $stLeaveStmt->execute(['student_id' => $student_id]);
                $stLeaves = $stLeaveStmt->fetchAll();

                $classesPassed = 0;
                $presentCount = 0;
                $leaveCount = 0;
                $totalHoursPassed = 0.0;
                $attendedHours = 0.0;

                foreach ($slots as $slot) {
                    $dayName = $slot['day_of_week'];
                    $timeSlot = $slot['time_slot'];
                    $dayNum = $dayMap[$dayName] ?? 1;
                    $slotHours = getSlotDurationHours($timeSlot);

                    for ($w = 1; $w <= 7; $w++) {
                        $slotDate = clone $semester_start;
                        $daysOffset = ($w - 1) * 7 + ($dayNum - 1);
                        $slotDate->modify("+{$daysOffset} days");

                        $sessionDate = $slotDate->format('Y-m-d');
                        $key = $slot['slot_id'] . '_' . $sessionDate;

                        // If this original slot was replaced, it does not count as a passed class
                        if (isset($courseReplacedMap[$key])) {
                            continue;
                        }

                        [$slotStartTime, $slotEndTime] = getSlotStartAndEndTime($sessionDate, $timeSlot);

                        $hasMarked = isset($stMarkedMap[$key]);
                        $mLeave = false;
                        foreach ($stLeaves as $l) {
                            if ($sessionDate >= $l['start_date'] && $sessionDate <= $l['end_date']) {
                                $mLeave = true;
                                break;
                            }
                        }

                        $isAttended = ($hasMarked && ($stMarkedMap[$key]['status'] === 'Present' || $stMarkedMap[$key]['status'] === 'Late' || $stMarkedMap[$key]['status'] === 'Leave')) || ($mLeave && $now >= $slotEndTime);

                        if ($now >= $slotEndTime || $isAttended) {
                            $classesPassed++;
                            $totalHoursPassed += $slotHours;

                            if ($hasMarked && ($stMarkedMap[$key]['status'] === 'Present' || $stMarkedMap[$key]['status'] === 'Late')) {
                                $presentCount++;
                                $attendedHours += $slotHours;
                            } else if ($hasMarked && $stMarkedMap[$key]['status'] === 'Leave') {
                                $leaveCount++;
                                $attendedHours += $slotHours;
                            } else if ($mLeave) {
                                $leaveCount++;
                                $attendedHours += $slotHours;
                            }
                        }
                    }
                }

                // Add passed or attended replacement classes to classesPassed
                foreach ($repsForCourse as $rf) {
                    [$rStartTime, $rEndTime] = getSlotStartAndEndTime($rf['replacement_date'], $rf['replacement_time']);
                    $repHours = getSlotDurationHours($rf['replacement_time']);

                    $repKey = $rf['slot_id'] . '_' . $rf['replacement_date'];
                    $hasMarked = isset($stMarkedMap[$repKey]);
                    $mLeave = false;
                    foreach ($stLeaves as $l) {
                        if ($rf['replacement_date'] >= $l['start_date'] && $rf['replacement_date'] <= $l['end_date']) {
                            $mLeave = true;
                            break;
                        }
                    }

                    $isAttended = ($hasMarked && ($stMarkedMap[$repKey]['status'] === 'Present' || $stMarkedMap[$repKey]['status'] === 'Late' || $stMarkedMap[$repKey]['status'] === 'Leave')) || ($mLeave && $now >= $rEndTime);

                    if ($now >= $rEndTime || $isAttended) {
                        $classesPassed++;
                        $totalHoursPassed += $repHours;

                        if ($hasMarked && ($stMarkedMap[$repKey]['status'] === 'Present' || $stMarkedMap[$repKey]['status'] === 'Late')) {
                            $presentCount++;
                            $attendedHours += $repHours;
                        } else if ($hasMarked && $stMarkedMap[$repKey]['status'] === 'Leave') {
                            $leaveCount++;
                            $attendedHours += $repHours;
                        } else if ($mLeave) {
                            $leaveCount++;
                            $attendedHours += $repHours;
                        }
                    }
                }

                $attended = $presentCount + $leaveCount;
                $absentCount = max(0, $classesPassed - $attended);
                // Attendance percentage based on contact hours: (attended_hours / total_hours_passed) * 100%
                $percentage = $totalHoursPassed > 0 
                    ? min(100, (int) round(($attendedHours / $totalHoursPassed) * 100)) 
                    : ($attendedHours > 0 ? 100 : 0);

                $summary[] = [
                    'course' => $c['subject'],
                    'code' => $code,
                    'attended' => $attended,
                    'present_count' => $presentCount,
                    'absent_count' => $absentCount,
                    'leave_count' => $leaveCount,
                    'classes_passed' => $classesPassed,
                    'total' => $classesPassed,
                    'attended_hours' => round($attendedHours, 1),
                    'total_hours' => round($totalHoursPassed, 1),
                    'percentage' => $percentage,
                ];
            }

            echo json_encode(["status" => "success", "data" => $summary]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 2.5 Get overall attendance summary for all courses taught by a staff member
    if ($action === 'get_staff_summary') {
        $staff_id = $_GET['staff_id'] ?? null;
        autoMarkEndedClassesAbsent($conn);
        if (!$staff_id) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing staff_id"]);
            exit();
        }

        try {
            $stmt = $conn->prepare("SELECT DISTINCT ts.course_code, ts.subject 
                FROM timetable_slots ts 
                WHERE ts.staff_user_id = :staff_id 
                ORDER BY ts.course_code ASC");
            $stmt->execute(['staff_id' => $staff_id]);
            $courses = $stmt->fetchAll();

            $semester_start = new DateTime('2026-11-02 00:00:00');
            $now = new DateTime();
            $dayMap = [
                'Monday' => 1,
                'Tuesday' => 2,
                'Wednesday' => 3,
                'Thursday' => 4,
                'Friday' => 5,
                'Saturday' => 6,
                'Sunday' => 7
            ];

            $summary = [];
            foreach ($courses as $c) {
                $code = $c['course_code'];

                // Get all slots taught by this staff for this course
                $slotStmt = $conn->prepare("SELECT slot_id, day_of_week, time_slot, type, class_group, room 
                    FROM timetable_slots 
                    WHERE staff_user_id = :staff_id AND course_code = :course_code
                    ORDER BY FIELD(day_of_week, 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'), time_slot ASC");
                $slotStmt->execute(['staff_id' => $staff_id, 'course_code' => $code]);
                $slots = $slotStmt->fetchAll();

                // Fetch approved replacement classes for this course and staff first
                $repStmt = $conn->prepare("SELECT 
                    request_id,
                    user_id,
                    slot_id,
                    week_number,
                    course_code,
                    course_name,
                    original_date,
                    original_time,
                    replacement_date,
                    replacement_time,
                    venue,
                    reason,
                    status,
                    DATE_FORMAT(replacement_date, '%d %b %Y') AS formatted_replacement_date,
                    DATE_FORMAT(original_date, '%d %b %Y') AS formatted_original_date
                FROM replacement_class_requests 
                WHERE user_id = :staff_id AND course_code = :course_code AND status = 'Approved'
                ORDER BY replacement_date ASC");
                $repStmt->execute(['staff_id' => $staff_id, 'course_code' => $code]);
                $replacementClasses = $repStmt->fetchAll();

                $staffReplacedMap = [];
                foreach ($replacementClasses as $rep) {
                    $staffReplacedMap[$rep['slot_id'] . '_' . $rep['original_date']] = $rep;
                }

                // Calculate classes passed up to now across 7 weeks
                $classesPassed = 0;
                foreach ($slots as $slot) {
                    $dayName = $slot['day_of_week'];
                    $timeSlot = $slot['time_slot'];
                    $dayNum = $dayMap[$dayName] ?? 1;

                    for ($w = 1; $w <= 7; $w++) {
                        $slotDate = clone $semester_start;
                        $daysOffset = ($w - 1) * 7 + ($dayNum - 1);
                        $slotDate->modify("+{$daysOffset} days");

                        $sessionDate = $slotDate->format('Y-m-d');
                        $key = $slot['slot_id'] . '_' . $sessionDate;

                        // If this original slot was replaced, it does not count as a passed class
                        if (isset($staffReplacedMap[$key])) {
                            continue;
                        }

                        [$slotStartTime, $slotEndTime] = getSlotStartAndEndTime($sessionDate, $timeSlot);
                        if ($now >= $slotEndTime) {
                            $classesPassed++;
                        }
                    }
                }

                // Add passed replacement classes to classesPassed
                foreach ($replacementClasses as $rf) {
                    [$rStartTime, $rEndTime] = getSlotStartAndEndTime($rf['replacement_date'], $rf['replacement_time']);
                    if ($now >= $rEndTime) {
                        $classesPassed++;
                    }
                }

                // Get distinct enrolled students for this course under this staff (NO duplication)
                $enrStmt = $conn->prepare("SELECT DISTINCT ste.student_user_id, u.name 
                    FROM student_timetable_enrolments ste 
                    INNER JOIN timetable_slots ts ON ste.slot_id = ts.slot_id 
                    INNER JOIN users u ON ste.student_user_id = u.user_id 
                    WHERE ts.staff_user_id = :staff_id AND ts.course_code = :course_code
                    ORDER BY ste.student_user_id ASC");
                $enrStmt->execute(['staff_id' => $staff_id, 'course_code' => $code]);
                $enrolledStudents = $enrStmt->fetchAll();

                // Batch-fetch student enrolled slot IDs & specific class groups
                $stSlotStmt = $conn->prepare("SELECT ste.student_user_id, ste.slot_id, ts.class_group, ts.type
                    FROM student_timetable_enrolments ste
                    INNER JOIN timetable_slots ts ON ste.slot_id = ts.slot_id
                    WHERE ts.staff_user_id = :staff_id AND ts.course_code = :course_code");
                $stSlotStmt->execute(['staff_id' => $staff_id, 'course_code' => $code]);
                $stSlotRows = $stSlotStmt->fetchAll();

                $studentSlotsMap = [];
                $studentGroupMap = [];
                foreach ($stSlotRows as $ssr) {
                    $sidKey = $ssr['student_user_id'];
                    $studentSlotsMap[$sidKey][] = (string)$ssr['slot_id'];
                    if (!isset($studentGroupMap[$sidKey]) || (strpos($studentGroupMap[$sidKey], 'All Groups') !== false && strpos($ssr['class_group'], 'All Groups') === false)) {
                        $studentGroupMap[$sidKey] = $ssr['class_group'];
                    }
                }

                // Batch-fetch all marked attendance records for this course in ONE query (avoids N+1 timeout)
                $allMarkedStmt = $conn->prepare("SELECT sar.student_user_id, sar.record_id, sar.slot_id, sar.session_date, sar.status, sar.remark 
                    FROM student_attendance_records sar 
                    INNER JOIN timetable_slots ts ON sar.slot_id = ts.slot_id 
                    WHERE ts.staff_user_id = :staff_id AND ts.course_code = :course_code");
                $allMarkedStmt->execute(['staff_id' => $staff_id, 'course_code' => $code]);
                $allMarkedRows = $allMarkedStmt->fetchAll();
                $allMarkedByStudent = [];
                foreach ($allMarkedRows as $mrRow) {
                    $allMarkedByStudent[$mrRow['student_user_id']][$mrRow['slot_id'] . '_' . $mrRow['session_date']] = $mrRow;
                }

                // Batch-fetch all approved leave applications in ONE query (avoids N+1 timeout)
                $allLeavesStmt = $conn->prepare("SELECT student_id, start_date, end_date, reason FROM leave_applications WHERE status = 'Approved'");
                $allLeavesStmt->execute();
                $allLeavesRows = $allLeavesStmt->fetchAll();
                $allLeavesByStudent = [];
                foreach ($allLeavesRows as $alRow) {
                    $allLeavesByStudent[$alRow['student_id']][] = $alRow;
                }

                $studentList = [];
                $totalAttendedAll = 0;
                $totalPresentAll = 0;
                $totalLeaveAll = 0;
                $totalAttendedHoursAll = 0.0;
                $totalHoursAll = 0.0;
                $studentsAtRisk = 0;
                $studentsSafe = 0;

                foreach ($enrolledStudents as $st) {
                    $sid = $st['student_user_id'];
                    $studentGroup = $studentGroupMap[$sid] ?? 'Group 1';
                    $enrolledSlotIds = $studentSlotsMap[$sid] ?? [];

                    $stMarkedMap = $allMarkedByStudent[$sid] ?? [];
                    $stLeaves = $allLeavesByStudent[$sid] ?? [];

                    // Build session-by-session breakdown for this student (strictly for their enrolled slots)
                    $studentSessions = [];
                    $stPresent = 0;
                    $stLeave = 0;
                    $stTotalHours = 0.0;
                    $stAttendedHours = 0.0;
                    $stClassesPassed = 0;

                    foreach ($slots as $slot) {
                        $slotId = (string)$slot['slot_id'];
                        // Skip slots that this student is not enrolled in (e.g. Group 2 tutorial when student is Group 1)
                        if (!in_array($slotId, $enrolledSlotIds, true)) {
                            continue;
                        }

                        $dayName = $slot['day_of_week'];
                        $timeSlot = $slot['time_slot'];
                        $dayNum = $dayMap[$dayName] ?? 1;
                        $slotHours = getSlotDurationHours($timeSlot);

                        for ($w = 1; $w <= 7; $w++) {
                            $slotDate = clone $semester_start;
                            $daysOffset = ($w - 1) * 7 + ($dayNum - 1);
                            $slotDate->modify("+{$daysOffset} days");

                            $sessionDate = $slotDate->format('Y-m-d');
                            $key = $slotId . '_' . $sessionDate;
                            $hasMarked = isset($stMarkedMap[$key]);
                            $isReplaced = isset($staffReplacedMap[$key]);

                            // If this original slot was replaced, do NOT include in student sessions
                            if ($isReplaced) {
                                continue;
                            }

                            // Check leave
                            $mLeave = null;
                            foreach ($stLeaves as $l) {
                                if ($sessionDate >= $l['start_date'] && $sessionDate <= $l['end_date']) {
                                    $mLeave = $l;
                                    break;
                                }
                            }

                            [$slotStartTime, $slotEndTime] = getSlotStartAndEndTime($sessionDate, $timeSlot);

                            if ($now >= $slotEndTime || $hasMarked || $mLeave !== null) {
                                $stClassesPassed++;
                            }

                            // Approved leave application attendance record ONLY shows after the specific class ends!
                            if ($mLeave !== null) {
                                if ($now >= $slotEndTime) {
                                    $sessStatus = 'Leave';
                                    $sessRemark = $mLeave['reason'];
                                    $stLeave++;
                                    $stAttendedHours += $slotHours;
                                    $stTotalHours += $slotHours;
                                } else {
                                    // Class has not ended yet: do NOT show in session breakdown!
                                    continue;
                                }
                            } else if ($hasMarked) {
                                if ($stMarkedMap[$key]['status'] === 'Leave' && $now < $slotEndTime) {
                                    continue;
                                }
                                $sessStatus = $stMarkedMap[$key]['status'];
                                $sessRemark = $stMarkedMap[$key]['remark'] ?? '';
                                if ($sessStatus === 'Present') {
                                    $stPresent++;
                                    $stAttendedHours += $slotHours;
                                } else if ($sessStatus === 'Leave') {
                                    $stLeave++;
                                    $stAttendedHours += $slotHours;
                                }
                                $stTotalHours += $slotHours;
                            } else if ($now >= $slotEndTime) {
                                $sessStatus = 'Absent';
                                $sessRemark = '';
                                $stTotalHours += $slotHours;
                            } else {
                                // Future class not held: do not show
                                continue;
                            }

                            $studentSessions[] = [
                                'slot_id' => $slotId,
                                'session_date' => $sessionDate,
                                'session_datetime' => $slotStartTime->format('Y-m-d H:i:s'),
                                'formatted_date' => $slotDate->format('d M Y') . ' (' . substr($dayName, 0, 3) . ')',
                                'time_slot' => $timeSlot,
                                'type' => $slot['type'],
                                'room' => $slot['room'],
                                'status' => $sessStatus,
                                'remark' => $sessRemark,
                                'is_replacement' => false,
                                'week_number' => $w,
                            ];
                        }
                    }

                    // Add replacement classes for slots this student is enrolled in
                    foreach ($replacementClasses as $rep) {
                        $repSlotId = (string)$rep['slot_id'];
                        if (!in_array($repSlotId, $enrolledSlotIds, true)) {
                            continue;
                        }

                        $repDateStr = $rep['replacement_date'];
                        $repKey = $repSlotId . '_' . $repDateStr;

                        [$rStartTime, $rEndTime] = getSlotStartAndEndTime($repDateStr, $rep['replacement_time']);
                        $hasMarked = isset($stMarkedMap[$repKey]);

                        $mLeave = null;
                        foreach ($stLeaves as $l) {
                            if ($repDateStr >= $l['start_date'] && $repDateStr <= $l['end_date']) {
                                $mLeave = $l;
                                break;
                            }
                        }

                        $repNote = "Replacement for " . date('d/m/Y', strtotime($rep['original_date']));
                        $repHours = getSlotDurationHours($rep['replacement_time']);

                        if ($now >= $rEndTime || $hasMarked || $mLeave !== null) {
                            $stClassesPassed++;
                        }

                        if ($mLeave !== null) {
                            if ($now >= $rEndTime) {
                                $sessStatus = 'Leave';
                                $sessRemark = $mLeave['reason'] . " ($repNote)";
                                $stLeave++;
                                $stAttendedHours += $repHours;
                                $stTotalHours += $repHours;
                            } else {
                                $sessStatus = 'Scheduled';
                                $sessRemark = $repNote;
                            }
                        } else if ($hasMarked) {
                            $sessStatus = $stMarkedMap[$repKey]['status'];
                            $sessRemark = ($stMarkedMap[$repKey]['remark'] ?? '') . " ($repNote)";
                            if ($sessStatus === 'Present') {
                                $stPresent++;
                                $stAttendedHours += $repHours;
                            } else if ($sessStatus === 'Leave') {
                                $stLeave++;
                                $stAttendedHours += $repHours;
                            }
                            $stTotalHours += $repHours;
                        } else if ($now >= $rEndTime) {
                            $sessStatus = 'Absent';
                            $sessRemark = $repNote;
                            $stTotalHours += $repHours;
                        } else {
                            $sessStatus = 'Scheduled';
                            $sessRemark = $repNote;
                        }

                        $studentSessions[] = [
                            'slot_id' => $repSlotId,
                            'session_date' => $repDateStr,
                            'session_datetime' => $rStartTime->format('Y-m-d H:i:s'),
                            'formatted_date' => date('d M Y', strtotime($repDateStr)) . ' (' . date('D', strtotime($repDateStr)) . ')',
                            'time_slot' => $rep['replacement_time'],
                            'type' => 'Replacement',
                            'room' => $rep['venue'],
                            'status' => $sessStatus,
                            'remark' => $sessRemark,
                            'is_replacement' => true,
                            'week_number' => $rep['week_number'],
                        ];
                    }

                    // Sort student sessions descending by datetime
                    usort($studentSessions, function ($a, $b) {
                        return strcmp($b['session_datetime'], $a['session_datetime']);
                    });

                    $stAttended = $stPresent + $stLeave;
                    $stAbsent = max(0, $stClassesPassed - $stAttended);

                    $stPct = $stTotalHours > 0 ? min(100, (int) round(($stAttendedHours / $stTotalHours) * 100)) : ($stAttendedHours > 0 ? 100 : 0);
                    $stStatus = $stPct >= 80 ? 'Safe' : 'At Risk';
                    if ($stPct >= 80) {
                        $studentsSafe++;
                    } else {
                        $studentsAtRisk++;
                    }
                    $totalAttendedAll += $stAttended;
                    $totalPresentAll += $stPresent;
                    $totalLeaveAll += $stLeave;
                    $totalAttendedHoursAll += $stAttendedHours;
                    $totalHoursAll += $stTotalHours;

                    $studentList[] = [
                        'student_id' => $sid,
                        'name' => $st['name'],
                        'class_group' => $studentGroup,
                        'attended' => $stAttended,
                        'present_count' => $stPresent,
                        'absent_count' => $stAbsent,
                        'leave_count' => $stLeave,
                        'attended_hours' => round($stAttendedHours, 1),
                        'total_hours' => round($stTotalHours, 1),
                        'classes_passed' => $stClassesPassed,
                        'percentage' => $stPct,
                        'status' => $stStatus,
                        'sessions' => $studentSessions,
                    ];
                }

                $totalExpected = count($enrolledStudents) * $classesPassed;
                $totalAbsentAll = max(0, $totalExpected - $totalAttendedAll);
                $coursePct = $totalHoursAll > 0 ? min(100, (int) round(($totalAttendedHoursAll / $totalHoursAll) * 100)) : ($totalExpected > 0 ? min(100, (int) round(($totalAttendedAll / $totalExpected) * 100)) : 0);

                $summary[] = [
                    'course' => $c['subject'],
                    'code' => $code,
                    'classes_passed' => $classesPassed,
                    'total_students' => count($enrolledStudents),
                    'total_attended' => $totalAttendedAll,
                    'total_present' => $totalPresentAll,
                    'total_absent' => $totalAbsentAll,
                    'total_leave' => $totalLeaveAll,
                    'total_attended_hours' => round($totalAttendedHoursAll, 1),
                    'total_hours' => round($totalHoursAll, 1),
                    'percentage' => $coursePct,
                    'status' => $coursePct >= 80 ? 'Safe' : 'At Risk',
                    'students_safe' => $studentsSafe,
                    'students_at_risk' => $studentsAtRisk,
                    'students' => $studentList,
                    'slots' => $slots,
                    'replacement_classes' => $replacementClasses
                ];
            }

            echo json_encode(["status" => "success", "data" => $summary]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 3. Get all students' attendance for a specific session (For Teaching Staff view)
    if ($action === 'get_session_records') {
        $slot_id = $_GET['slot_id'] ?? null;
        $session_date = $_GET['session_date'] ?? date('Y-m-d');
        autoMarkEndedClassesAbsent($conn, null, $slot_id, $session_date);

        if (!$slot_id) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing slot_id"]);
            exit();
        }

        try {
            // Get enrolled students and their attendance status, joining approved leave applications
            $stmt = $conn->prepare("SELECT 
                u.user_id AS student_id,
                u.name AS student_name,
                ts.class_group,
                sar.record_id,
                IF(sar.record_id IS NOT NULL, 1, 0) AS has_record,
                IF(la.application_id IS NOT NULL, 'Leave', IF(sar.record_id IS NOT NULL, sar.status, '')) AS status,
                sar.marked_at,
                CASE 
                    WHEN la.application_id IS NOT NULL THEN '—'
                    WHEN (sar.status = 'Present' OR sar.status = 'Late') AND sar.marked_at IS NOT NULL THEN DATE_FORMAT(sar.marked_at, '%d/%m/%Y, %h:%i %p')
                    ELSE '—'
                END AS marked_time,
                IF(sar.marked_at IS NOT NULL, DATE_FORMAT(sar.marked_at, '%d/%m/%Y, %h:%i %p'), '—') AS formatted_datetime,
                IF(la.application_id IS NOT NULL, la.reason, IFNULL(sar.remark, '')) AS remark
            FROM student_timetable_enrolments ste
            INNER JOIN users u ON ste.student_user_id = u.user_id
            INNER JOIN timetable_slots ts ON ste.slot_id = ts.slot_id
            LEFT JOIN student_attendance_records sar ON (sar.slot_id = ste.slot_id AND sar.student_user_id = u.user_id AND sar.session_date = :session_date)
            LEFT JOIN leave_applications la ON (la.student_id = u.user_id AND la.status = 'Approved' AND :session_date BETWEEN la.start_date AND la.end_date)
            WHERE ste.slot_id = :slot_id
            ORDER BY u.name ASC");

            $stmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
            $students = $stmt->fetchAll();

            echo json_encode([
                "status" => "success",
                "slot_id" => $slot_id,
                "session_date" => $session_date,
                "total_enrolled" => count($students),
                "data" => $students
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }
}

// -------------------------------------------------------------
// POST REQUESTS
// -------------------------------------------------------------
if ($method === 'POST') {
    $input = json_decode(file_get_contents('php://input'), true);
    $postAction = $input['action'] ?? ($action ?? '');

    // 1. Staff generates 6-digit code (valid for 15 mins; only when previous expired)
    if ($postAction === 'generate_code') {
        $slot_id = $input['slot_id'] ?? null;
        $staff_user_id = $input['staff_user_id'] ?? null;
        $session_date = $input['session_date'] ?? date('Y-m-d');

        if (!$slot_id || !$staff_user_id) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing slot_id or staff_user_id"]);
            exit();
        }

        try {
            // Check if there is an active unexpired code
            $checkStmt = $conn->prepare("SELECT 
                session_id, 
                attendance_code, 
                expires_at, 
                TIMESTAMPDIFF(SECOND, NOW(), expires_at) AS remaining_seconds,
                TIMESTAMPDIFF(MINUTE, NOW(), expires_at) AS remaining_minutes
            FROM attendance_sessions 
            WHERE slot_id = :slot_id AND session_date = :session_date AND status = 'active' AND expires_at > NOW()
            ORDER BY created_at DESC LIMIT 1");

            $checkStmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
            $activeCode = $checkStmt->fetch();

            if ($activeCode) {
                // Rule: New code can ONLY be generated after current code is invalid
                http_response_code(400);
                echo json_encode([
                    "status" => "error",
                    "code_exists" => true,
                    "current_code" => $activeCode['attendance_code'],
                    "expires_at" => $activeCode['expires_at'],
                    "remaining_seconds" => (int) $activeCode['remaining_seconds'],
                    "message" => "Current attendance code {$activeCode['attendance_code']} is still active and valid for another {$activeCode['remaining_minutes']} minute(s). A new code can only be generated after it expires."
                ]);
                exit();
            }

            // Mark older codes for this session as expired
            $expireStmt = $conn->prepare("UPDATE attendance_sessions SET status = 'expired' WHERE slot_id = :slot_id AND session_date = :session_date");
            $expireStmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);

            // Count previous rounds generated today for this session
            $countStmt = $conn->prepare("SELECT COUNT(*) FROM attendance_sessions WHERE slot_id = :slot_id AND session_date = :session_date");
            $countStmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
            $roundNumber = (int) $countStmt->fetchColumn() + 1;

            // Generate secure random 6-digit code
            $newCode = strval(mt_rand(100000, 999999));

            // Format session_id as SESS_{SLOT}_{YYYYMMDD}_R{ROUND} (e.g. SESS_SLOT032_20261114_R01)
            $cleanDate = str_replace('-', '', $session_date);
            $roundStr = 'R' . str_pad($roundNumber, 2, '0', STR_PAD_LEFT);
            $sessionId = "SESS_{$slot_id}_{$cleanDate}_{$roundStr}";

            // Insert new session code with 15-minute expiration
            $insertStmt = $conn->prepare("INSERT INTO attendance_sessions 
                (session_id, slot_id, staff_user_id, session_date, attendance_code, created_at, expires_at, status) 
                VALUES (:session_id, :slot_id, :staff_user_id, :session_date, :attendance_code, NOW(), DATE_ADD(NOW(), INTERVAL 15 MINUTE), 'active')");

            $insertStmt->execute([
                'session_id' => $sessionId,
                'slot_id' => $slot_id,
                'staff_user_id' => $staff_user_id,
                'session_date' => $session_date,
                'attendance_code' => $newCode
            ]);

            // Fetch newly created timestamps
            $fetchStmt = $conn->prepare("SELECT created_at, expires_at, TIMESTAMPDIFF(SECOND, NOW(), expires_at) AS remaining_seconds FROM attendance_sessions WHERE session_id = :session_id");
            $fetchStmt->execute(['session_id' => $sessionId]);
            $sessData = $fetchStmt->fetch();

            // Fetch all codes for this session
            $historyStmt = $conn->prepare("SELECT 
                session_id, 
                slot_id, 
                attendance_code, 
                created_at, 
                expires_at,
                status,
                IF(expires_at > NOW(), 'active', 'expired') AS computed_status,
                DATE_FORMAT(created_at, '%h:%i %p') AS formatted_created,
                DATE_FORMAT(expires_at, '%h:%i %p') AS formatted_expires
            FROM attendance_sessions 
            WHERE slot_id = :slot_id AND session_date = :session_date 
            ORDER BY created_at ASC");
            $historyStmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
            $allSessions = $historyStmt->fetchAll();

            $allCodesList = [];
            $rNum = 1;
            foreach ($allSessions as $s) {
                $isExp = ($s['computed_status'] === 'expired' || $s['status'] === 'expired');
                $allCodesList[] = [
                    'session_id' => $s['session_id'],
                    'code' => $s['attendance_code'],
                    'round_number' => $rNum++,
                    'is_expired' => $isExp,
                    'created_at' => $s['created_at'],
                    'expires_at' => $s['expires_at'],
                    'formatted_created' => $s['formatted_created'],
                    'formatted_expires' => $s['formatted_expires'],
                ];
            }

            http_response_code(201);
            echo json_encode([
                "status" => "success",
                "round_number" => $roundNumber,
                "message" => "6-Digit Attendance Code" . ($roundNumber > 1 ? " (Round $roundNumber)" : "") . " generated successfully (Valid for 15 minutes)",
                "session_id" => $sessionId,
                "attendance_code" => $newCode,
                "created_at" => $sessData['created_at'],
                "expires_at" => $sessData['expires_at'],
                "valid_duration_seconds" => (int) $sessData['remaining_seconds'],
                "all_codes" => $allCodesList
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 1b. Staff immediately ends/expires active 15-minute window
    if ($postAction === 'expire_code' || $postAction === 'end_code_window') {
        $slot_id = $input['slot_id'] ?? null;
        $session_date = $input['session_date'] ?? date('Y-m-d');
        autoMarkEndedClassesAbsent($conn, null, $slot_id, $session_date);
        $attendance_code = $input['attendance_code'] ?? null;

        if (!$slot_id) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing slot_id"]);
            exit();
        }

        try {
            if ($attendance_code) {
                $updStmt = $conn->prepare("UPDATE attendance_sessions 
                    SET status = 'expired', expires_at = NOW() 
                    WHERE slot_id = :slot_id AND session_date = :session_date AND attendance_code = :code");
                $updStmt->execute([
                    'slot_id' => $slot_id,
                    'session_date' => $session_date,
                    'code' => $attendance_code
                ]);
            } else {
                $updStmt = $conn->prepare("UPDATE attendance_sessions 
                    SET status = 'expired', expires_at = NOW() 
                    WHERE slot_id = :slot_id AND session_date = :session_date AND (status = 'active' OR expires_at > NOW())");
                $updStmt->execute([
                    'slot_id' => $slot_id,
                    'session_date' => $session_date
                ]);
            }

            // Fetch all codes for this session (for history/expired list)
            $historyStmt = $conn->prepare("SELECT 
                session_id, 
                slot_id, 
                attendance_code, 
                created_at, 
                expires_at,
                status,
                IF(expires_at > NOW(), 'active', 'expired') AS computed_status,
                DATE_FORMAT(created_at, '%h:%i %p') AS formatted_created,
                DATE_FORMAT(expires_at, '%h:%i %p') AS formatted_expires
            FROM attendance_sessions 
            WHERE slot_id = :slot_id AND session_date = :session_date 
            ORDER BY created_at ASC");
            $historyStmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
            $allSessions = $historyStmt->fetchAll();

            $allCodesList = [];
            $rNum = 1;
            foreach ($allSessions as $s) {
                $isExp = ($s['computed_status'] === 'expired' || $s['status'] === 'expired');
                $allCodesList[] = [
                    'session_id' => $s['session_id'],
                    'code' => $s['attendance_code'],
                    'round_number' => $rNum++,
                    'is_expired' => $isExp,
                    'created_at' => $s['created_at'],
                    'expires_at' => $s['expires_at'],
                    'formatted_created' => $s['formatted_created'],
                    'formatted_expires' => $s['formatted_expires'],
                ];
            }

            // Count total rounds today
            $roundStmt = $conn->prepare("SELECT COUNT(*) FROM attendance_sessions WHERE slot_id = :slot_id AND session_date = :session_date");
            $roundStmt->execute(['slot_id' => $slot_id, 'session_date' => $session_date]);
            $totalRounds = (int) $roundStmt->fetchColumn();

            http_response_code(200);
            echo json_encode([
                "status" => "success",
                "message" => "Attendance code window ended. Code has been expired.",
                "round_number" => $totalRounds,
                "all_codes" => $allCodesList
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 2. Student marks attendance (only once per class session with valid code)
    if ($postAction === 'mark_attendance') {
        $student_user_id = $input['student_user_id'] ?? null;
        $slot_id = $input['slot_id'] ?? null;
        $session_date = $input['session_date'] ?? date('Y-m-d');
        $attendance_code = trim($input['attendance_code'] ?? '');

        // When running on AWS EC2 cloud server or local Wi-Fi, allow attendance verification with valid code
        $isCloudServer = (!empty($_SERVER['HTTP_HOST']) && (strpos($_SERVER['HTTP_HOST'], '3.106.236.66') !== false || strpos($_SERVER['HTTP_HOST'], 'amazonaws.com') !== false)) || (isset($_SERVER['SERVER_ADDR']) && strpos($_SERVER['SERVER_ADDR'], '172.31.') === 0);
        $allowedNetworks = ['192.168.0.0/16', '10.0.0.0/8', '172.16.0.0/12', '127.0.0.1/32', '::1/128'];
        $clientIp = $_SERVER['REMOTE_ADDR'] ?? '';
        $ipAllowed = $isCloudServer;
        if (!$ipAllowed) {
            foreach ($allowedNetworks as $net) {
                if (attendance_ip_in_cidr($clientIp, $net)) { $ipAllowed = true; break; }
            }
        }
        if (!$ipAllowed) {
            http_response_code(403);
            echo json_encode([
                "status" => "error",
                "message" => "Attendance can only be taken when connected to campus/home network. Your current IP ($clientIp) is not allowed."
            ]);
            exit();
        }

        if (!$student_user_id || empty($attendance_code)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing student_user_id or attendance_code"]);
            exit();
        }

        try {
            // Auto-resolve slot_id from active unexpired attendance session if not explicitly provided
            if (empty($slot_id)) {
                $findSlot = $conn->prepare("SELECT slot_id FROM attendance_sessions WHERE attendance_code = :code AND session_date = :session_date AND status = 'active' AND expires_at > NOW() ORDER BY created_at DESC LIMIT 1");
                $findSlot->execute(['code' => $attendance_code, 'session_date' => $session_date]);
                $foundSlot = $findSlot->fetch();
                if ($foundSlot) {
                    $slot_id = $foundSlot['slot_id'];
                } else {
                    // Fallback: pick session from today with this code
                    $fallback = $conn->prepare("SELECT slot_id FROM attendance_sessions WHERE attendance_code = :code AND session_date = :session_date ORDER BY created_at DESC LIMIT 1");
                    $fallback->execute(['code' => $attendance_code, 'session_date' => $session_date]);
                    $fb = $fallback->fetch();
                    if ($fb) {
                        $slot_id = $fb['slot_id'];
                    } else {
                        // Global fallback
                        $fallbackGlobal = $conn->prepare("SELECT slot_id FROM attendance_sessions WHERE attendance_code = :code ORDER BY created_at DESC LIMIT 1");
                        $fallbackGlobal->execute(['code' => $attendance_code]);
                        $fbg = $fallbackGlobal->fetch();
                        if ($fbg) {
                            $slot_id = $fbg['slot_id'];
                        }
                    }
                }
            }

            if (empty($slot_id)) {
                http_response_code(400);
                echo json_encode(["status" => "error", "message" => "Invalid or expired attendance code. Please check with your lecturer."]);
                exit();
            }
            // Check 1: Check if student has approved leave for this session
            $leaveCheck = $conn->prepare("SELECT application_id, reason_category, reason FROM leave_applications 
                WHERE student_id = :student_id 
                  AND status = 'Approved' 
                  AND :session_date BETWEEN start_date AND end_date 
                LIMIT 1");
            $leaveCheck->execute([
                'student_id' => $student_user_id,
                'session_date' => $session_date
            ]);
            $approvedLeave = $leaveCheck->fetch();

            // Check existing attendance record
            $dupCheck = $conn->prepare("SELECT record_id, status, marked_at, DATE_FORMAT(marked_at, '%h:%i %p') AS formatted_time, DATE_FORMAT(marked_at, '%d/%m/%Y, %h:%i %p') AS formatted_datetime 
                FROM student_attendance_records 
                WHERE slot_id = :slot_id AND session_date = :session_date AND student_user_id = :student_user_id");
            $dupCheck->execute([
                'slot_id' => $slot_id,
                'session_date' => $session_date,
                'student_user_id' => $student_user_id
            ]);
            $existingRecord = $dupCheck->fetch();

            if ($approvedLeave || ($existingRecord && strtolower($existingRecord['status']) === 'leave')) {
                http_response_code(409); // Conflict
                echo json_encode([
                    "status" => "error",
                    "leave_approved" => true,
                    "message" => "Your leave application has already been approved for this class session."
                ]);
                exit();
            }

            if ($existingRecord && strtolower($existingRecord['status']) === 'present') {
                http_response_code(409); // Conflict
                echo json_encode([
                    "status" => "error",
                    "already_marked" => true,
                    "marked_at" => $existingRecord['marked_at'],
                    "formatted_time" => $existingRecord['formatted_time'],
                    "formatted_datetime" => $existingRecord['formatted_datetime'],
                    "message" => "You have already marked attendance for this session today at {$existingRecord['formatted_time']}."
                ]);
                exit();
            }

            // Check 2: Verify if attendance code exists for this session
            $codeCheck = $conn->prepare("SELECT session_id, expires_at, status 
                FROM attendance_sessions 
                WHERE slot_id = :slot_id 
                  AND session_date = :session_date 
                  AND attendance_code = :attendance_code 
                ORDER BY created_at DESC LIMIT 1");
            $codeCheck->execute([
                'slot_id' => $slot_id,
                'session_date' => $session_date,
                'attendance_code' => $attendance_code
            ]);
            $foundCode = $codeCheck->fetch();

            if (!$foundCode) {
                http_response_code(400);
                echo json_encode([
                    "status" => "error",
                    "invalid_code" => true,
                    "message" => "Invalid 6-digit attendance code. Please check the code provided by your lecturer."
                ]);
                exit();
            }

            // Check if 15 minutes expired
            $isExpired = (strtotime($foundCode['expires_at']) <= time()) || ($foundCode['status'] !== 'active');
            if ($isExpired) {
                http_response_code(400);
                echo json_encode([
                    "status" => "error",
                    "code_expired" => true,
                    "message" => "This attendance code has expired (valid for 15 minutes only). Please wait for your lecturer to generate the next attendance code."
                ]);
                exit();
            }

            // Check 3: Insert student attendance record
            $cleanDate = str_replace('-', '', $session_date);
            $recordId = "REC_{$slot_id}_{$cleanDate}_{$student_user_id}";
            $insertRecord = $conn->prepare("INSERT INTO student_attendance_records 
                (record_id, slot_id, session_date, student_user_id, code_used, status, marked_at, remark) 
                VALUES (:record_id, :slot_id, :session_date, :student_user_id, :code_used, 'Present', NOW(), 'Verified via Code')
                ON DUPLICATE KEY UPDATE status = 'Present', code_used = :code_used_up, marked_at = NOW(), remark = 'Verified via Code'");

            $insertRecord->execute([
                'record_id' => $recordId,
                'slot_id' => $slot_id,
                'session_date' => $session_date,
                'student_user_id' => $student_user_id,
                'code_used' => $attendance_code,
                'code_used_up' => $attendance_code
            ]);

            // Fetch course details
            $slotDetails = $conn->prepare("SELECT ts.course_code, ts.subject, ts.type, ts.room, ts.class_group, u.name AS lecturer_name 
                FROM timetable_slots ts 
                LEFT JOIN users u ON ts.staff_user_id = u.user_id 
                WHERE ts.slot_id = :slot_id");
            $slotDetails->execute(['slot_id' => $slot_id]);
            $slotInfo = $slotDetails->fetch();

            // Fetch the recorded marked_at time
            $timeStmt = $conn->prepare("SELECT marked_at, DATE_FORMAT(marked_at, '%h:%i %p') AS formatted_time FROM student_attendance_records WHERE record_id = :record_id");
            $timeStmt->execute(['record_id' => $recordId]);
            $timeData = $timeStmt->fetch();

            http_response_code(201);
            echo json_encode([
                "status" => "success",
                "message" => "Attendance successfully marked!",
                "record_id" => $recordId,
                "status_label" => "Present",
                "course_code" => $slotInfo['course_code'] ?? '',
                "subject" => $slotInfo['subject'] ?? 'Course Session',
                "type" => $slotInfo['type'] ?? 'Lecture',
                "room" => $slotInfo['room'] ?? '',
                "lecturer" => $slotInfo['lecturer_name'] ?? 'Academic Staff',
                "marked_at" => $timeData['marked_at'],
                "formatted_time" => $timeData['formatted_time']
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 3. Staff manually updates an individual student's attendance status
    if ($postAction === 'update_student_status') {
        $slot_id = $input['slot_id'] ?? null;
        $student_user_id = $input['student_user_id'] ?? null;
        $session_date = $input['session_date'] ?? date('Y-m-d');
        $status = $input['status'] ?? 'Absent';
        $remark = $input['remark'] ?? '';

        if (!$slot_id || !$student_user_id) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing slot_id or student_user_id"]);
            exit();
        }

        // Dynamically resolve student_user_id against users table
        $uStmt = $conn->prepare("SELECT user_id FROM users WHERE user_id = :uid OR email = :email OR email LIKE :email_prefix OR firebase_uid = :fuid LIMIT 1");
        $uStmt->execute([
            'uid' => $student_user_id,
            'email' => $student_user_id,
            'email_prefix' => $student_user_id . '@%',
            'fuid' => $student_user_id
        ]);
        $foundSid = $uStmt->fetchColumn();
        if ($foundSid) {
            $student_user_id = $foundSid;
        }

        try {
            $checkStmt = $conn->prepare("SELECT record_id FROM student_attendance_records 
                WHERE slot_id = :slot_id AND student_user_id = :student_user_id AND session_date = :session_date");
            $checkStmt->execute([
                'slot_id' => $slot_id,
                'student_user_id' => $student_user_id,
                'session_date' => $session_date
            ]);
            $existing = $checkStmt->fetch();

            if ($existing) {
                $updateStmt = $conn->prepare("UPDATE student_attendance_records 
                    SET status = :status, remark = :remark, marked_at = IF(:status = 'Present', NOW(), NULL) 
                    WHERE record_id = :record_id");
                $updateStmt->execute([
                    'status' => $status,
                    'remark' => $remark,
                    'record_id' => $existing['record_id']
                ]);
            } else {
                $cleanDate = str_replace('-', '', $session_date);
                $record_id = "REC_{$slot_id}_{$cleanDate}_{$student_user_id}";
                $insertStmt = $conn->prepare("INSERT INTO student_attendance_records 
                    (record_id, slot_id, session_date, student_user_id, code_used, status, marked_at, remark)
                    VALUES (:record_id, :slot_id, :session_date, :student_user_id, 'MANUAL', :status, IF(:status = 'Present', NOW(), NULL), :remark)");
                $insertStmt->execute([
                    'record_id' => $record_id,
                    'slot_id' => $slot_id,
                    'session_date' => $session_date,
                    'student_user_id' => $student_user_id,
                    'status' => $status,
                    'remark' => $remark
                ]);
            }

            $fetchUpdated = $conn->prepare("SELECT marked_at, DATE_FORMAT(marked_at, '%d/%m/%Y, %h:%i %p') AS formatted_datetime FROM student_attendance_records WHERE record_id = :record_id");
            $fetchUpdated->execute(['record_id' => $existing ? $existing['record_id'] : $record_id]);
            $updatedRow = $fetchUpdated->fetch();
            $markedTime = ($status === 'Present' && $updatedRow && $updatedRow['formatted_datetime']) ? $updatedRow['formatted_datetime'] : '—';

            echo json_encode([
                "status" => "success",
                "message" => "Attendance updated to $status",
                "slot_id" => $slot_id,
                "student_id" => $student_user_id,
                "attendance_status" => $status,
                "marked_time" => $markedTime
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }

    // 4. Staff batch updates all students' status for a session
    if ($postAction === 'batch_update_status') {
        $slot_id = $input['slot_id'] ?? null;
        $student_ids = $input['student_ids'] ?? [];
        $session_date = $input['session_date'] ?? date('Y-m-d');
        $status = $input['status'] ?? 'Absent';
        $remark = $input['remark'] ?? 'Batch updated by lecturer';

        if (!$slot_id || empty($student_ids)) {
            http_response_code(400);
            echo json_encode(["status" => "error", "message" => "Missing slot_id or student_ids"]);
            exit();
        }

        try {
            foreach ($student_ids as $sid) {
                $checkStmt = $conn->prepare("SELECT record_id FROM student_attendance_records 
                    WHERE slot_id = :slot_id AND student_user_id = :student_user_id AND session_date = :session_date");
                $checkStmt->execute([
                    'slot_id' => $slot_id,
                    'student_user_id' => $sid,
                    'session_date' => $session_date
                ]);
                $existing = $checkStmt->fetch();

                if ($existing) {
                    $updateStmt = $conn->prepare("UPDATE student_attendance_records 
                        SET status = :status, remark = :remark, marked_at = IF(:status = 'Present', NOW(), NULL) 
                        WHERE record_id = :record_id");
                    $updateStmt->execute([
                        'status' => $status,
                        'remark' => $remark,
                        'record_id' => $existing['record_id']
                    ]);
                } else {
                    $cleanDate = str_replace('-', '', $session_date);
                    $record_id = "REC_{$slot_id}_{$cleanDate}_{$sid}";
                    $insertStmt = $conn->prepare("INSERT INTO student_attendance_records 
                        (record_id, slot_id, session_date, student_user_id, code_used, status, marked_at, remark)
                        VALUES (:record_id, :slot_id, :session_date, :student_user_id, 'MANUAL', :status, IF(:status = 'Present', NOW(), NULL), :remark)");
                    $insertStmt->execute([
                        'record_id' => $record_id,
                        'slot_id' => $slot_id,
                        'session_date' => $session_date,
                        'student_user_id' => $sid,
                        'status' => $status,
                        'remark' => $remark
                    ]);
                }
            }

            echo json_encode([
                "status" => "success",
                "message" => "Batch updated " . count($student_ids) . " students to $status"
            ]);
        } catch (PDOException $e) {
            http_response_code(500);
            echo json_encode(["status" => "error", "message" => $e->getMessage()]);
        }
        exit();
    }
}
?>