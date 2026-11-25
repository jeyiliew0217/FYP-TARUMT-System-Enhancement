<?php
// Rebuild timetable_slots (DFT Y3S2 core + RBC Y1S1), student_timetable_enrolments, replacement_class_requests link data.
// Usage: php rebuild_timetable.php dry|apply
require_once __DIR__ . '/../tarumt_api/config/db.php';
global $conn;
$apply = (($argv[1] ?? 'dry') === 'apply');
function q($c, $sql, $p = []) { $s = $c->prepare($sql); $s->execute($p); return $s->fetchAll(PDO::FETCH_ASSOC); }
function tm($t) { [$a, $b] = array_map('trim', explode('-', $t)); $f = fn($x) => intval(substr($x,0,2))*60 + intval(substr($x,3,2)); return [$f($a), $f($b)]; }
function fmt($m) { return sprintf('%02d:%02d', intdiv($m,60), $m%60); }
function ov($a1,$b1,$a2,$b2) { return $a1 < $b2 && $a2 < $b1; }
$DAYS = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
function dayOf($date) { return date('l', strtotime($date)); }
$now = date('Y-m-d H:i:s');

// ---------- 1. Load ----------
$students = q($conn, "SELECT user_id,course,year,semester,batch,`group` g FROM users WHERE role='Student' ORDER BY user_id");
$staffAll = q($conn, "SELECT user_id,name,course FROM users WHERE role='Staff' ORDER BY user_id");
$slots = [];
foreach (q($conn, "SELECT * FROM timetable_slots") as $s) $slots[$s['slot_id']] = $s;

// ---------- 2. Core DFT Y3S2 definition ----------
$FAC = 'FOCS DFT Y3S2';
$C = [ 'AACS3013' => 'Database Engineering', 'AACS3064' => 'Mobile Application Development',
       'AACS3073' => 'Cloud Computing & Architecture', 'AACS3083' => 'Software Project Management' ];
// id => [staff, day, time, course, group, type, room]
$core = [
 'SLOT001' => ['S0001','Saturday','14:00 - 16:00','AACS3013','ALL','Lecture','DK A'],
 'SLOT002' => ['S0001','Monday','09:00 - 11:00','AACS3064','ALL','Lecture','DK B'],
 'SLOT003' => ['S0001','Tuesday','10:00 - 12:00','AACS3073','ALL','Lecture','DK C'],
 'SLOT004' => ['S0002','Wednesday','14:00 - 16:00','AACS3083','ALL','Lecture','DK A'],
 // Group 1
 'SLOT005' => ['S0001','Saturday','06:00 - 10:00','AACS3064','G1','Practical','Lab B201'],
 'SLOT006' => ['S0001','Monday','13:00 - 14:00','AACS3013','G1','Tutorial','Room B104'],
 'SLOT007' => ['S0001','Tuesday','14:00 - 17:00','AACS3013','G1','Practical','Lab B203'],
 'SLOT008' => ['S0001','Wednesday','10:00 - 11:00','AACS3064','G1','Tutorial','Room B105'],
 'SLOT009' => ['S0001','Thursday','09:00 - 12:00','AACS3073','G1','Practical','Lab B204'],
 'SLOT010' => ['S0001','Friday','09:00 - 10:00','AACS3073','G1','Tutorial','Room B102'],
 'SLOT011' => ['S0002','Monday','14:00 - 17:00','AACS3083','G1','Practical','Lab B202'],
 'SLOT193' => ['S0002','Thursday','15:00 - 16:00','AACS3083','G1','Tutorial','Room B106'],
 // Group 2
 'SLOT012' => ['S0001','Monday','15:00 - 16:00','AACS3013','G2','Tutorial','Room B104'],
 'SLOT013' => ['S0001','Wednesday','11:00 - 14:00','AACS3013','G2','Practical','Lab B203'],
 'SLOT014' => ['S0001','Thursday','13:00 - 14:00','AACS3064','G2','Tutorial','Room B105'],
 'SLOT015' => ['S0003','Saturday','06:00 - 10:00','AACS3064','G2','Practical','Lab B202'],
 'SLOT016' => ['S0001','Friday','10:00 - 11:00','AACS3073','G2','Tutorial','Room B102'],
 'SLOT017' => ['S0001','Thursday','14:00 - 17:00','AACS3073','G2','Practical','Lab B204'],
 'SLOT194' => ['S0002','Tuesday','14:00 - 15:00','AACS3083','G2','Tutorial','Room B106'],
 'SLOT195' => ['S0002','Friday','14:00 - 17:00','AACS3083','G2','Practical','Lab B202'],
];
// remove old DFT Y3S2 slots, then put the core set
foreach ($slots as $id => $s) if (strpos($s['class_group'], $FAC) === 0) unset($slots[$id]);
foreach ($core as $id => $d) {
  $slots[$id] = ['slot_id'=>$id,'staff_user_id'=>$d[0],'day_of_week'=>$d[1],'time_slot'=>$d[2],'course_code'=>$d[3],
    'subject'=>$C[$d[3]],'class_group'=>$FAC.' '.($d[4]==='ALL' ? '(All Groups)' : $d[4]),'room'=>$d[6],'type'=>$d[5]];
}

// ---------- 3. Busy registry helpers (regular timetable) ----------
function staffBusy($slots, $staff, $day, $a, $b, $ignore=null) {
  foreach ($slots as $id=>$s) { if ($id===$ignore) continue; if ($s['staff_user_id']!==$staff || $s['day_of_week']!==$day) continue; [$x,$y]=tm($s['time_slot']); if (ov($a,$b,$x,$y)) return true; } return false; }
function groupBusy($slots, $cg, $day, $a, $b) { // cg = "FAC COURSE YxSy" ; groupTag = G1 etc. passed as array of class_groups
  foreach ($slots as $id=>$s) { if (!in_array($s['class_group'], $cg, true) || $s['day_of_week']!==$day) continue; [$x,$y]=tm($s['time_slot']); if (ov($a,$b,$x,$y)) return true; } return false; }
function roomBusy($slots, $room, $day, $a, $b) {
  foreach ($slots as $id=>$s) { if ($s['room']!==$room || $s['day_of_week']!==$day) continue; [$x,$y]=tm($s['time_slot']); if (ov($a,$b,$x,$y)) return true; } return false; }

// ---------- 4. RBC Y1S1 (batch 111111, Group 1) - no slots exist: create ----------
$hasRbc = false; foreach ($slots as $s) if (strpos($s['class_group'], 'FCCI RBC Y1S1') === 0) $hasRbc = true;
$nextId = 196;
if (!$hasRbc) {
  $rb = ['FCCI RBC Y1S1 (All Groups)','FCCI RBC Y1S1 G1']; $courses = [['RBC1013','RBC Core Theory I'],['RBC1024','RBC Applied Studio II'],['RBC1033','RBC Advanced Seminar III']];
  $spec = [ // type, courseIdx, staff, dur(min), group idx, room
    ['Lecture',0,'S0011',120,0,'DK 10'],['Lecture',1,'S0011',120,0,'DK 10'],['Lecture',2,'S0017',120,0,'DK 10'],
    ['Tutorial',0,'S0011',60,1,'Room B110'],['Tutorial',1,'S0011',60,1,'Room B110'],
    ['Practical',1,'S0011',180,1,'Lab C210'],['Practical',2,'S0017',120,1,'Lab C210'] ];
  foreach ($spec as $sp) {
    $placed = false;
    foreach (['Monday','Tuesday','Wednesday','Thursday','Friday'] as $day) { foreach ([8,9,10,11,13,14,15,16] as $h) {
      $a = $h*60; $b = $a+$sp[3]; if ($b > 18*60) continue;
      if (staffBusy($slots,$sp[2],$day,$a,$b) || groupBusy($slots,$rb,$day,$a,$b) || roomBusy($slots,$sp[5],$day,$a,$b)) continue;
      $id = sprintf('SLOT%03d', $nextId++);
      $slots[$id] = ['slot_id'=>$id,'staff_user_id'=>$sp[2],'day_of_week'=>$day,'time_slot'=>fmt($a).' - '.fmt($b),'course_code'=>$courses[$sp[1]][0],
        'subject'=>$courses[$sp[1]][1],'class_group'=>$rb[$sp[4]],'room'=>$sp[5],'type'=>$sp[0]];
      $placed = true; break 2; } }
    if (!$placed) echo "!! could not place RBC slot\n";
  }
}

// ---------- 4b. Resolve room double-bookings (different classes, same room, overlapping time) ----------
ksort($slots);
$placedRooms = []; $roomFixes = 0;
foreach ($slots as $id => &$s) {
  [$a,$b] = tm($s['time_slot']);
  $clash = function($room) use (&$placedRooms,$s,$a,$b) {
    foreach ($placedRooms as $p) { if ($p['room']!==$room || $p['day']!==$s['day_of_week'] || $p['cg']===$s['class_group']) continue; if (ov($a,$b,$p['a'],$p['b'])) return true; } return false; };
  if ($clash($s['room'])) {
    preg_match('/^(.*?)(\d+)$/', $s['room'], $m); $pref = $m[1] ?? ($s['room'].' '); $num = intval($m[2] ?? 0);
    for ($k=1; $k<=30; $k++) { $cand = $pref.($num + 50*$k); if (!$clash($cand)) { $s['room'] = $cand; $roomFixes++; break; } }
  }
  $placedRooms[] = ['room'=>$s['room'],'day'=>$s['day_of_week'],'cg'=>$s['class_group'],'a'=>$a,'b'=>$b];
}
unset($s);
echo "room double-bookings resolved: $roomFixes\n";

// ---------- 5. Enrolments: every student gets all slots of their cohort ----------
function cg($st) { return 'Y'.$st['year'].'S'.$st['semester']; }
$enrol = []; // student => [slot ids]
foreach ($students as $st) {
  $gnum = preg_replace('/\D/','',$st['g']); $tag = cg($st);
  $mine = [];
  foreach ($slots as $id=>$s) {
    if (!preg_match('/^\w+ '.$st['course'].' '.$tag.' (\(All Groups\)|G'.$gnum.')$/', $s['class_group'])) continue;
    $mine[] = $id;
  }
  // DFD Y2S3 has two parallel lecture sets (one per batch)
  if ($st['course']==='DFD' && $st['year']==2 && $st['semester']==3) {
    $drop = ($st['batch']==='202511') ? ['SLOT151','SLOT152','SLOT153'] : ['SLOT067','SLOT068','SLOT069'];
    $mine = array_values(array_diff($mine, $drop));
  }
  $enrol[$st['user_id']] = $mine;
}
$slotStudents = []; foreach ($enrol as $u=>$ids) foreach ($ids as $id) $slotStudents[$id][] = $u;

// ---------- 6. Validation: student overlaps / staff overlaps / room overlaps ----------
$problems = 0;
foreach ($enrol as $u=>$ids) { for ($i=0;$i<count($ids);$i++) for ($j=$i+1;$j<count($ids);$j++) { $A=$slots[$ids[$i]]; $B=$slots[$ids[$j]]; if ($A['day_of_week']!==$B['day_of_week']) continue; [$a1,$b1]=tm($A['time_slot']); [$a2,$b2]=tm($B['time_slot']); if (ov($a1,$b1,$a2,$b2)) { echo "STUDENT CLASH $u {$ids[$i]} x {$ids[$j]}\n"; $problems++; } } }
$ids = array_keys($slots);
for ($i=0;$i<count($ids);$i++) for ($j=$i+1;$j<count($ids);$j++) { $A=$slots[$ids[$i]]; $B=$slots[$ids[$j]]; if ($A['day_of_week']!==$B['day_of_week']) continue; [$a1,$b1]=tm($A['time_slot']); [$a2,$b2]=tm($B['time_slot']); if (!ov($a1,$b1,$a2,$b2)) continue;
  if ($A['staff_user_id']===$B['staff_user_id']) { echo "STAFF CLASH {$A['staff_user_id']} {$ids[$i]} x {$ids[$j]}\n"; $problems++; }
  if ($A['room']===$B['room'] && $A['class_group']!==$B['class_group']) { echo "ROOM CLASH {$A['room']} {$ids[$i]} x {$ids[$j]}\n"; $problems++; } }
echo "slots: ".count($slots)."  students enrolled: ".count($enrol)."  enrolment rows: ".array_sum(array_map('count',$enrol))."  problems: $problems\n";
$zero = array_keys(array_filter($enrol, fn($x)=>count($x)==0)); echo "students with 0 slots: ".implode(',', $zero)."\n";

// ---------- 7. Replacements ----------
$reps = q($conn, "SELECT * FROM replacement_class_requests ORDER BY request_id");
$staffSlots = []; foreach ($slots as $id=>$s) $staffSlots[$s['staff_user_id']][] = $id;
foreach ($staffSlots as &$arr) sort($arr); unset($arr);
$repBusy = []; // key entity|date => [[a,b],..]
function rb(&$busy, $ent, $date, $a, $b) { $busy[$ent.'|'.$date][] = [$a,$b]; }
function rbBusy($busy, $ent, $date, $a, $b) { foreach ($busy[$ent.'|'.$date] ?? [] as [$x,$y]) if (ov($a,$b,$x,$y)) return true; return false; }
$newReps = []; $idx = 0;
foreach ($reps as $r) {
  $uid = $r['user_id']; $mine = $staffSlots[$uid] ?? [];
  if (!$mine) { echo "!! staff $uid has no slots (REQ {$r['request_id']})\n"; $newReps[] = $r; continue; }
  $od = $r['original_date']; $wd = dayOf($od);
  $slotId = null;
  if (isset($slots[$r['slot_id']]) && $slots[$r['slot_id']]['staff_user_id']===$uid && $slots[$r['slot_id']]['day_of_week']===$wd) $slotId = $r['slot_id'];
  if (!$slotId) foreach ($mine as $cand) if ($slots[$cand]['day_of_week']===$wd) { $slotId = $cand; break; }
  if (!$slotId) { $slotId = $mine[$idx % count($mine)]; $target = $slots[$slotId]['day_of_week'];
    $monday = date('Y-m-d', strtotime('monday this week', strtotime($od))); $od = date('Y-m-d', strtotime($monday.' +'.array_search($target,$DAYS).' day')); $wd = $target; }
  $idx++;
  $S = $slots[$slotId]; [$sa,$sb] = tm($S['time_slot']); $dur = $sb-$sa;
  $stus = $slotStudents[$slotId] ?? [];
  $ok = function($date,$a,$b) use ($slots,$S,$stus,$enrol,$repBusy,$uid,$slotId) {
    $day = dayOf($date); if ($day==='Sunday') return false;
    if (staffBusy($slots,$uid,$day,$a,$b,$slotId)) return false;
    if (rbBusy($repBusy,'staff:'.$uid,$date,$a,$b)) return false;
    if (rbBusy($repBusy,'room:'.$S['room'],$date,$a,$b)) return false;
    foreach ($slots as $id=>$x) { if ($id===$slotId || $x['room']!==$S['room'] || $x['day_of_week']!==$day) continue; [$p,$q2]=tm($x['time_slot']); if (ov($a,$b,$p,$q2)) return false; }
    foreach ($stus as $u) { if (rbBusy($repBusy,'stu:'.$u,$date,$a,$b)) return false;
      foreach ($enrol[$u] as $eid) { if ($eid===$slotId) continue; $x=$slots[$eid]; if ($x['day_of_week']!==$day) continue; [$p,$q2]=tm($x['time_slot']); if (ov($a,$b,$p,$q2)) return false; } }
    return true; };
  // try existing replacement slot first
  $rd = $r['replacement_date']; [$ra,$rbm] = tm($r['replacement_time']);
  $good = ($rbm-$ra)===$dur && $rd > $od && $ok($rd,$ra,$rbm);
  if (!$good) {
    $found = false;
    for ($d=1; $d<=10 && !$found; $d++) { $date = date('Y-m-d', strtotime($od." +$d day"));
      foreach ([10,14,16,8,9,11,13,15,17,18,19] as $h) { $a=$h*60; $b=$a+$dur; if ($b>20*60) continue; if ($ok($date,$a,$b)) { $rd=$date; $ra=$a; $rbm=$b; $found=true; break; } } }
    if (!$found) echo "!! no free replacement slot for {$r['request_id']}\n";
  }
  rb($repBusy,'staff:'.$uid,$rd,$ra,$rbm); rb($repBusy,'room:'.$S['room'],$rd,$ra,$rbm); foreach ($stus as $u) rb($repBusy,'stu:'.$u,$rd,$ra,$rbm);
  $r['slot_id']=$slotId; $r['course_code']=$S['course_code']; $r['course_name']=$S['subject']; $r['class_type']=$S['type'];
  $r['original_date']=$od; $r['original_time']=$S['time_slot']; $r['replacement_date']=$rd; $r['replacement_time']=fmt($ra).' - '.fmt($rbm); $r['venue']=$S['room'];
  $newReps[] = $r;
}
echo "replacements prepared: ".count($newReps)."\n";
foreach ($newReps as $r) if ($r['user_id']==='S0001') echo "S0001 REP {$r['request_id']} {$r['slot_id']} {$r['course_code']} {$r['class_type']} orig {$r['original_date']} {$r['original_time']} -> {$r['replacement_date']} {$r['replacement_time']} {$r['venue']} [{$r['status']}]\n";

if (!$apply) { echo "DRY RUN - nothing written\n"; exit; }

// ---------- 8. Apply ----------
$conn->beginTransaction();
try {
  $conn->exec("SET FOREIGN_KEY_CHECKS=0");
  $conn->exec("DELETE FROM student_timetable_enrolments");
  // slots upsert
  $up = $conn->prepare("INSERT INTO timetable_slots (slot_id,staff_user_id,day_of_week,time_slot,course_code,subject,class_group,room,type,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,NULL)
    ON DUPLICATE KEY UPDATE staff_user_id=VALUES(staff_user_id),day_of_week=VALUES(day_of_week),time_slot=VALUES(time_slot),course_code=VALUES(course_code),subject=VALUES(subject),class_group=VALUES(class_group),room=VALUES(room),type=VALUES(type),updated_at=NOW()");
  foreach ($slots as $s) $up->execute([$s['slot_id'],$s['staff_user_id'],$s['day_of_week'],$s['time_slot'],$s['course_code'],$s['subject'],$s['class_group'],$s['room'],$s['type'],$s['created_at'] ?? $now]);
  // delete obsolete slots (not in $slots)
  $keep = array_keys($slots); $in = implode(',', array_fill(0,count($keep),'?'));
  $conn->prepare("DELETE FROM timetable_slots WHERE slot_id NOT IN ($in)")->execute($keep);
  // enrolments
  $ins = $conn->prepare("INSERT INTO student_timetable_enrolments (enrolment_id,student_user_id,slot_id,created_at) VALUES (?,?,?,?)");
  $n = 0; foreach ($enrol as $u=>$ids) foreach ($ids as $id) $ins->execute([sprintf('ENR%05d', ++$n), $u, $id, $now]);
  // replacements
  $upd = $conn->prepare("UPDATE replacement_class_requests SET slot_id=?,course_code=?,course_name=?,class_type=?,original_date=?,original_time=?,replacement_date=?,replacement_time=?,venue=?,updated_at=NOW() WHERE request_id=?");
  foreach ($newReps as $r) $upd->execute([$r['slot_id'],$r['course_code'],$r['course_name'],$r['class_type'],$r['original_date'],$r['original_time'],$r['replacement_date'],$r['replacement_time'],$r['venue'],$r['request_id']]);
  $conn->exec("SET FOREIGN_KEY_CHECKS=1");
  $conn->commit();
  echo "APPLIED: slots=".count($slots)." enrolments=$n replacements=".count($newReps)."\n";
} catch (Throwable $e) { $conn->rollBack(); echo "ROLLBACK: ".$e->getMessage()."\n"; }
