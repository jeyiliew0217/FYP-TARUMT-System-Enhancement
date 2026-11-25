<?php
require_once __DIR__ . '/../config/db.php';

$student_id = isset($_GET['student_id']) ? $_GET['student_id'] : null;
$staff_id = isset($_GET['staff_id']) ? $_GET['staff_id'] : null;
$day = isset($_GET['day']) ? $_GET['day'] : null;
$class_group = isset($_GET['class_group']) ? $_GET['class_group'] : null;

try {
    if ($student_id) {
        // Query timetable for a specific student via student_timetable_enrolments
        $sql = "SELECT 
                    ts.slot_id,
                    ts.staff_user_id,
                    u.name AS lecturer,
                    u.email AS lecturer_email,
                    ts.day_of_week,
                    ts.time_slot,
                    ts.course_code,
                    ts.subject,
                    ts.class_group,
                    ts.room,
                    ts.type
                FROM student_timetable_enrolments ste
                INNER JOIN timetable_slots ts ON ste.slot_id = ts.slot_id
                INNER JOIN users u ON ts.staff_user_id = u.user_id
                WHERE ste.student_user_id = :student_id";
        
        $params = ['student_id' => $student_id];

        if ($day) {
            $sql .= " AND ts.day_of_week = :day";
            $params['day'] = $day;
        }

        $sql .= " ORDER BY FIELD(ts.day_of_week, 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'), ts.time_slot ASC";

        $stmt = $conn->prepare($sql);
        $stmt->execute($params);
        $slots = $stmt->fetchAll();

    } elseif ($staff_id) {
        // Query timetable for a specific teaching staff
        $sql = "SELECT 
                    ts.slot_id,
                    ts.staff_user_id,
                    u.name AS lecturer,
                    u.email AS lecturer_email,
                    ts.day_of_week,
                    ts.time_slot,
                    ts.course_code,
                    ts.subject,
                    ts.class_group,
                    ts.room,
                    ts.type,
                    (SELECT COUNT(*) FROM student_timetable_enrolments ste WHERE ste.slot_id = ts.slot_id) AS enrolled_students_count
                FROM timetable_slots ts
                INNER JOIN users u ON ts.staff_user_id = u.user_id
                WHERE ts.staff_user_id = :staff_id";

        $params = ['staff_id' => $staff_id];

        if ($day) {
            $sql .= " AND ts.day_of_week = :day";
            $params['day'] = $day;
        }

        $sql .= " ORDER BY FIELD(ts.day_of_week, 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'), ts.time_slot ASC";

        $stmt = $conn->prepare($sql);
        $stmt->execute($params);
        $slots = $stmt->fetchAll();

    } else {
        // General query across all timetable slots
        $sql = "SELECT 
                    ts.slot_id,
                    ts.staff_user_id,
                    u.name AS lecturer,
                    u.email AS lecturer_email,
                    ts.day_of_week,
                    ts.time_slot,
                    ts.course_code,
                    ts.subject,
                    ts.class_group,
                    ts.room,
                    ts.type,
                    (SELECT COUNT(*) FROM student_timetable_enrolments ste WHERE ste.slot_id = ts.slot_id) AS enrolled_students_count
                FROM timetable_slots ts
                INNER JOIN users u ON ts.staff_user_id = u.user_id
                WHERE 1=1";

        $params = [];

        if ($day) {
            $sql .= " AND ts.day_of_week = :day";
            $params['day'] = $day;
        }

        if ($class_group) {
            $sql .= " AND ts.class_group = :class_group";
            $params['class_group'] = $class_group;
        }

        $sql .= " ORDER BY FIELD(ts.day_of_week, 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'), ts.time_slot ASC";

        $stmt = $conn->prepare($sql);
        $stmt->execute($params);
        $slots = $stmt->fetchAll();
    }

    echo json_encode([
        "status" => "success",
        "count" => count($slots),
        "data" => $slots
    ]);

} catch (PDOException $e) {
    http_response_code(500);
    echo json_encode([
        "status" => "error",
        "message" => $e->getMessage()
    ]);
}
?>
