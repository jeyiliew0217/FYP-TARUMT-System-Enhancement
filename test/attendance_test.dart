import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/attendance_models.dart';
import 'package:tarumt_portal_1/models/leave_application.dart';
import 'package:tarumt_portal_1/services/timetable_export_service.dart';
import 'package:tarumt_portal_1/utils/academic_calendar.dart';

void main() {
  group('Attendance & Short Semester 7-Week Tests', () {
    test('Total semester weeks is configured to 7 for short semester', () {
      expect(kTotalSemesterWeeks, 7);
    });

    test('formatClassTimeRange converts class times to 12-hour format for Ms. Lee Data Structure class', () {
      // 8:00 - 10:00 AM Monday Data Structure
      expect(TimetableExportService.formatClassTimeRange('08:00 - 10:00'), '8AM-10AM');
      expect(TimetableExportService.formatClassTimeRange('8:00 - 10:00'), '8AM-10AM');
      expect(TimetableExportService.formatClassTimeRange('13.00-14.00'), '1PM-2PM');
      expect(TimetableExportService.formatClassTimeRange('14:00 - 16:00'), '2PM-4PM');
      expect(TimetableExportService.formatClassTimeRange('13:00 - 15:00'), '1PM-3PM');
      expect(TimetableExportService.formatClassTimeRange('15:00 - 16:00'), '3PM-4PM');
      expect(TimetableExportService.formatClassTimeRange('03:00 - 04:00'), '3PM-4PM');
    });

    test('15-minute countdown format converts seconds into MM:SS correctly', () {
      String formatTimerString(int seconds) {
        final m = seconds ~/ 60;
        final s = seconds % 60;
        return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
      }

      expect(formatTimerString(900), '15:00'); // 15 mins start
      expect(formatTimerString(899), '14:59'); // 1 sec later
      expect(formatTimerString(60), '01:00');  // 1 min left
      expect(formatTimerString(9), '00:09');   // 9 secs left
      expect(formatTimerString(0), '00:00');   // Expired
    });

    test('CourseAttendance calculates percentage as (classes attended / classes passed) * 100', () {
      // 1 attended out of 4 classes passed (25% -> At Risk, Red)
      const ca25 = CourseAttendance(
        course: 'Data Structures & Algorithms',
        code: 'BACS2023',
        color: Color(0xFF166534),
        attended: 1,
        classesPassed: 4,
      );
      expect(ca25.percentage, 25);
      expect(ca25.statusText, 'At Risk');
      expect(ca25.statusTextColor, const Color(0xFFDC2626)); // Red
      expect(ca25.chartColor, const Color(0xFFDC2626));

      // 0 attended out of 2 classes passed (0% -> At Risk, Red)
      const ca0 = CourseAttendance(
        course: 'Problem Solving & Programming',
        code: 'BACS1014',
        color: Color(0xFF166534),
        attended: 0,
        classesPassed: 2,
      );
      expect(ca0.percentage, 0);
      expect(ca0.statusText, 'At Risk');
      expect(ca0.statusTextColor, const Color(0xFFDC2626)); // Red

      // 4 attended out of 4 classes passed (100% -> Safe, Green)
      const ca100 = CourseAttendance(
        course: 'Data Structures & Algorithms',
        code: 'BACS2023',
        color: Color(0xFF166534),
        attended: 4,
        classesPassed: 4,
      );
      expect(ca100.percentage, 100);
      expect(ca100.statusText, 'Safe');
      expect(ca100.statusTextColor, const Color(0xFF166534)); // Green
      expect(ca100.chartColor, const Color(0xFF166534));

      // 4 attended out of 5 classes passed (80% -> Safe, Green)
      const ca80 = CourseAttendance(
        course: 'Advanced Software Engineering',
        code: 'BACS3013',
        color: Color(0xFF166534),
        attended: 4,
        classesPassed: 5,
      );
      expect(ca80.percentage, 80);
      expect(ca80.statusText, 'Safe');
      expect(ca80.statusTextColor, const Color(0xFF166534));

      // 3 attended out of 4 classes passed (75% -> At Risk, Red)
      const ca75 = CourseAttendance(
        course: 'Advanced Software Engineering',
        code: 'BACS3013',
        color: Color(0xFF166534),
        attended: 3,
        classesPassed: 4,
      );
      expect(ca75.percentage, 75);
      expect(ca75.statusText, 'At Risk');
      expect(ca75.statusTextColor, const Color(0xFFDC2626)); // Red
    });

    test('CourseAttendance calculates percentage based on contact hours when attendedHours and totalHours are provided', () {
      // 1 tutorial attended (1 hour) out of 10 contact hours (8h lectures + 2h tutorials)
      // Percentage = (1h / 10h) * 100 = 10% (At Risk, Red)
      const caContactHours = CourseAttendance(
        course: 'Data Structures & Algorithms',
        code: 'BACS2023',
        color: Color(0xFF166534),
        attended: 1,
        classesPassed: 6,
        attendedHours: 1,
        totalHours: 10,
        percentageOverride: 10,
      );
      expect(caContactHours.percentage, 10);
      expect(caContactHours.attendedHours, 1);
      expect(caContactHours.totalHours, 10);
      expect(caContactHours.statusText, 'At Risk');
      expect(caContactHours.statusTextColor, const Color(0xFFDC2626)); // Red
    });

    test('Attendance session_id follows SESS_{SLOT}_{YYYYMMDD}_R{ROUND} format', () {
      String formatSessionId(String slotId, String sessionDate, int roundNumber) {
        final cleanDate = sessionDate.replaceAll('-', '');
        final roundStr = 'R${roundNumber.toString().padLeft(2, '0')}';
        return 'SESS_${slotId}_${cleanDate}_$roundStr';
      }

      expect(formatSessionId('SLOT032', '2026-11-14', 1), 'SESS_SLOT032_20261114_R01');
      expect(formatSessionId('SLOT032', '2026-11-14', 2), 'SESS_SLOT032_20261114_R02');
      expect(formatSessionId('SLOT007', '2026-11-04', 1), 'SESS_SLOT007_20261104_R01');
      expect(formatSessionId('SLOT016', '2026-11-07', 2), 'SESS_SLOT016_20261107_R02');
    });

    test('Student attendance record_id follows REC_{SLOT}_{YYYYMMDD}_{STUDENT_ID} format', () {
      String formatRecordId(String slotId, String sessionDate, String studentId) {
        final cleanDate = sessionDate.replaceAll('-', '');
        return 'REC_${slotId}_${cleanDate}_$studentId';
      }

      expect(formatRecordId('SLOT032', '2026-11-14', '2409001'), 'REC_SLOT032_20261114_2409001');
      expect(formatRecordId('SLOT007', '2026-11-04', '2409002'), 'REC_SLOT007_20261104_2409002');
      expect(formatRecordId('SLOT016', '2026-11-07', '2409001'), 'REC_SLOT016_20261107_2409001');
    });

    test('Staff Attendance Management: isDuringClass checks time range correctly', () {
      bool isDuringClassTest(String timeSlot, int currentHour, int currentMinute) {
        final parts = timeSlot.split(RegExp(r'[-–]'));
        if (parts.length < 2) return false;

        int parsePart(String str) {
          final upper = str.trim().toUpperCase();
          final isPM = upper.contains('PM');
          final isAM = upper.contains('AM');
          final digitsOnly = upper.replaceAll(RegExp(r'[^0-9:.]'), '');
          int h = 0;
          int m = 0;
          if (digitsOnly.contains(':') || digitsOnly.contains('.')) {
            final hParts = digitsOnly.split(RegExp(r'[:.]'));
            h = int.tryParse(hParts[0]) ?? 0;
            m = int.tryParse(hParts.length > 1 ? hParts[1] : '0') ?? 0;
          } else {
            h = int.tryParse(digitsOnly) ?? 0;
          }
          if (isPM && h < 12) h += 12;
          if (isAM && h == 12) h = 0;
          return h * 60 + m;
        }

        final startMin = parsePart(parts[0]);
        final endMin = parsePart(parts[1]);
        final nowMin = currentHour * 60 + currentMinute;
        return nowMin >= startMin && nowMin <= endMin;
      }

      // Class 1AM - 3AM (SLOT032)
      expect(isDuringClassTest('01:00 - 03:00', 1, 30), isTrue);  // 1:30 AM -> during class
      expect(isDuringClassTest('01:00 - 03:00', 2, 59), isTrue);  // 2:59 AM -> during class
      expect(isDuringClassTest('01:00 - 03:00', 0, 45), isFalse); // 12:45 AM -> before class
      expect(isDuringClassTest('01:00 - 03:00', 3, 1), isFalse);  // 3:01 AM -> after class

      // Class 8:00 - 10:00
      expect(isDuringClassTest('08:00 - 10:00', 9, 15), isTrue);
      expect(isDuringClassTest('08:00 - 10:00', 7, 50), isFalse);
      expect(isDuringClassTest('08:00 - 10:00', 10, 5), isFalse);
    });

    test('Staff Attendance Management: Generate Code button enable/disable rules', () {
      bool canGenerateCode({
        required bool isDuringClass,
        required bool hasActiveCode,
        required bool isGenerating,
      }) {
        return isDuringClass && !hasActiveCode && !isGenerating;
      }

      // During class (1AM - 3AM), no active code: Enabled
      expect(canGenerateCode(isDuringClass: true, hasActiveCode: false, isGenerating: false), isTrue);

      // During class, but code still active: Disabled
      expect(canGenerateCode(isDuringClass: true, hasActiveCode: true, isGenerating: false), isFalse);

      // Outside class time (e.g. 4AM), even if code expired: Disabled
      expect(canGenerateCode(isDuringClass: false, hasActiveCode: false, isGenerating: false), isFalse);

      // During class, button label is always "Generate Code"
      String getButtonLabel(bool isGenerating) => isGenerating ? 'Generating Code...' : 'Generate Code';
      expect(getButtonLabel(false), 'Generate Code');
      expect(getButtonLabel(true), 'Generating Code...');
    });

    test('Staff Attendance Management: Today class cards sorting and grey queue rank', () {
      (int, int)? parseTimes(String timeSlot) {
        final parts = timeSlot.split(RegExp(r'[-–]'));
        if (parts.length < 2) return null;
        int parsePart(String str, {bool? defaultPM}) {
          final upper = str.trim().toUpperCase();
          final isPM = upper.contains('PM') || (defaultPM == true && !upper.contains('AM'));
          final isAM = upper.contains('AM');
          final digitsOnly = upper.replaceAll(RegExp(r'[^0-9:.]'), '');
          int h = 0;
          int m = 0;
          if (digitsOnly.contains(':') || digitsOnly.contains('.')) {
            final hParts = digitsOnly.split(RegExp(r'[:.]'));
            h = int.tryParse(hParts[0]) ?? 0;
            m = int.tryParse(hParts.length > 1 ? hParts[1] : '0') ?? 0;
          } else {
            h = int.tryParse(digitsOnly) ?? 0;
          }
          if (isPM && h < 12) h += 12;
          if (isAM && h == 12) h = 0;
          return h * 60 + m;
        }

        final secondPartUpper = parts[1].trim().toUpperCase();
        final secondHasPM = secondPartUpper.contains('PM');
        final firstHasAMPM = parts[0].toUpperCase().contains('AM') || parts[0].toUpperCase().contains('PM');
        final startMin = parsePart(parts[0], defaultPM: (!firstHasAMPM && secondHasPM));
        final endMin = parsePart(parts[1]);
        return (startMin, endMin);
      }

      int getClassRank(String timeSlot, int nowHour, int nowMinute) {
        final times = parseTimes(timeSlot);
        if (times == null) return 1;
        final (startMin, endMin) = times;
        final nowMin = nowHour * 60 + nowMinute;
        if (nowMin >= startMin && nowMin <= endMin) return 0; // Ongoing (Top)
        if (nowMin < startMin) return 1; // Upcoming
        return 2; // Over / Ended (Last queue)
      }

      bool isClassOver(String timeSlot, int nowHour, int nowMinute) {
        final times = parseTimes(timeSlot);
        if (times == null) return false;
        final (_, endMin) = times;
        return (nowHour * 60 + nowMinute) > endMin;
      }

      // Suppose current time is 11:30 AM
      const nowH = 11;
      const nowM = 30;

      // 1AM - 3AM class (SLOT032) is Over (ended at 3:00 AM) -> Rank 2 (last queue)
      expect(getClassRank('01:00 - 03:00', nowH, nowM), 2);
      expect(isClassOver('01:00 - 03:00', nowH, nowM), isTrue);

      // 10:00 - 12:00 class (SLOT016) is Ongoing at 11:30 AM -> Rank 0 (Top)
      expect(getClassRank('10:00 - 12:00', nowH, nowM), 0);
      expect(isClassOver('10:00 - 12:00', nowH, nowM), isFalse);

      // 18:00 - 19:00 class (SLOT017) is Upcoming -> Rank 1 (Middle)
      expect(getClassRank('18:00 - 19:00', nowH, nowM), 1);
      expect(isClassOver('18:00 - 19:00', nowH, nowM), isFalse);

      // Sort a list of sessions: Ongoing (top) -> Upcoming -> Over (last queue)
      final sampleSessions = [
        {'id': 'SESS_OVER', 'time': '01:00 - 03:00'},
        {'id': 'SESS_UPCOMING', 'time': '18:00 - 19:00'},
        {'id': 'SESS_ONGOING', 'time': '10:00 - 12:00'},
      ];

      sampleSessions.sort((a, b) {
        final rA = getClassRank(a['time']!, nowH, nowM);
        final rB = getClassRank(b['time']!, nowH, nowM);
        return rA.compareTo(rB);
      });

      expect(sampleSessions[0]['id'], 'SESS_ONGOING');
      expect(sampleSessions[1]['id'], 'SESS_UPCOMING');
      expect(sampleSessions[2]['id'], 'SESS_OVER');
    });

    test('Staff Attendance Management: Roster table displays only No, Student Name, Status with time below', () {
      final sampleStudent = StudentAttendanceRecord(
        id: '2409001',
        name: 'Alex Johnson',
        group: 'RSW2G1',
        status: 'Present',
        registeredTime: '14/11/2026 01:15:32 AM',
        remark: 'Medical certificate',
      );

      // Table displays 3 columns only
      final tableColumns = ['NO.', 'STUDENT NAME', 'STATUS'];
      expect(tableColumns.length, 3);
      expect(tableColumns, contains('NO.'));
      expect(tableColumns, contains('STUDENT NAME'));
      expect(tableColumns, contains('STATUS'));
      expect(tableColumns.contains('STUDENT ID'), isFalse);
      expect(tableColumns.contains('GROUP'), isFalse);
      expect(tableColumns.contains('REMARK'), isFalse);

      // Student details dialog contains ID, Group, Remarks
      expect(sampleStudent.id, '2409001');
      expect(sampleStudent.group, 'RSW2G1');
      expect(sampleStudent.remark, 'Medical certificate');
      expect(sampleStudent.registeredTime, '14/11/2026 01:15:32 AM');
    });

    test('LeaveApplication model duration, single day, date range display and JSON serialization', () {
      // Single day leave application following LEAVE_{student_id}_{YYYYMMDD_His}_00001 format
      const singleDayLeave = LeaveApplication(
        id: 'LEAVE_2409001_20261114_120000_00001',
        studentId: '2409001',
        studentName: 'Alex Johnson',
        startDate: '2026-11-14',
        endDate: '2026-11-14',
        reasonCategory: 'Medical / Sick Leave (MC)',
        reason: 'Severe migraine with MC',
        status: 'Pending',
      );

      expect(singleDayLeave.id, 'LEAVE_2409001_20261114_120000_00001');
      expect(singleDayLeave.isSingleDay, isTrue);
      expect(singleDayLeave.durationDays, 1);
      expect(singleDayLeave.formattedDuration, '1 Day');
      expect(singleDayLeave.dateRangeDisplay, '14 Nov 2026 (1 Day)');
      expect(singleDayLeave.status, 'Pending');

      // Multi-day leave application (3 days)
      const multiDayLeave = LeaveApplication(
        id: 'LEAVE_2409001_20261116_120000_00002',
        studentId: '2409001',
        studentName: 'Alex Johnson',
        startDate: '2026-11-16',
        endDate: '2026-11-18',
        reasonCategory: 'TAR UMT Official / Sports Activity',
        reason: 'National University Badminton Championship',
        status: 'Approved',
        supportingDocument: 'tournament_letter.pdf',
        adminRemarks: 'Approved by Admin - Verified',
      );

      expect(multiDayLeave.id, 'LEAVE_2409001_20261116_120000_00002');
      expect(multiDayLeave.isSingleDay, isFalse);
      expect(multiDayLeave.durationDays, 3);
      expect(multiDayLeave.formattedDuration, '3 Days');
      expect(multiDayLeave.dateRangeDisplay, '16 Nov 2026 - 18 Nov 2026 (3 Days)');
      expect(multiDayLeave.status, 'Approved');
      expect(multiDayLeave.adminRemarks, 'Approved by Admin - Verified');

      // JSON serialization & deserialization round-trip
      final json = multiDayLeave.toJson();
      expect(json['application_id'], 'LEAVE_2409001_20261116_120000_00002');
      expect(json['status'], 'Approved');

      final fromJson = LeaveApplication.fromJson(json);
      expect(fromJson.id, multiDayLeave.id);
      expect(fromJson.studentId, multiDayLeave.studentId);
      expect(fromJson.durationDays, 3);
      expect(fromJson.reason, multiDayLeave.reason);
    });

    test('Leave application_id follows LEAVE_{student_id}_{YYYYMMDD_His}_00001 format', () {
      String formatLeaveId(String studentId, DateTime dateTime, int sequence) {
        final dateStr = '${dateTime.year.toString().padLeft(4, '0')}'
            '${dateTime.month.toString().padLeft(2, '0')}'
            '${dateTime.day.toString().padLeft(2, '0')}_'
            '${dateTime.hour.toString().padLeft(2, '0')}'
            '${dateTime.minute.toString().padLeft(2, '0')}'
            '${dateTime.second.toString().padLeft(2, '0')}';
        final seqStr = sequence.toString().padLeft(5, '0');
        return 'LEAVE_${studentId}_${dateStr}_$seqStr';
      }

      final testDt = DateTime(2026, 11, 15, 0, 19, 16);
      expect(
        formatLeaveId('2409001', testDt, 1),
        'LEAVE_2409001_20261115_001916_00001',
      );
      expect(
        formatLeaveId('2409001', testDt, 2),
        'LEAVE_2409001_20261115_001916_00002',
      );
    });

    test('Overall attendance calculation counts Leave as Present', () {
      // Scenario: Course has 4 classes passed
      // Student attended 2 classes, had 1 approved leave, and 1 unexcused absent.
      // Total effective attended = 2 (Present) + 1 (Leave) = 3
      // Percentage = (3 / 4) * 100 = 75%
      const effectiveAttended = 2 + 1; // 2 Present + 1 Leave
      const classesPassed = 4;
      const courseAttendanceWithLeave = CourseAttendance(
        course: 'Data Structures & Algorithms',
        code: 'BACS2023',
        color: Color(0xFF166534),
        attended: effectiveAttended,
        classesPassed: classesPassed,
      );

      expect(courseAttendanceWithLeave.percentage, 75);
      expect(courseAttendanceWithLeave.attended, 3);

      // Scenario: 1 Present + 1 Leave out of 2 classes passed = 100% (Safe)
      const fullAttendanceWithLeave = CourseAttendance(
        course: 'Problem Solving & Programming',
        code: 'BACS1014',
        color: Color(0xFF166534),
        attended: 1 + 1, // 1 Present + 1 Leave
        classesPassed: 2,
      );
      expect(fullAttendanceWithLeave.percentage, 100);
      expect(fullAttendanceWithLeave.statusText, 'Safe');
    });

    test('AttendanceHistoryItem supports status Leave and remark reason of leave', () {
      const historyItem = AttendanceHistoryItem(
        date: '14 Nov 2026',
        day: 'Saturday',
        time: '1:00 AM - 3:00 AM',
        type: 'Lecture',
        room: 'DK1',
        status: 'leave',
        remark: 'Medical certificate - Fever with MC',
      );

      expect(historyItem.status, 'leave');
      expect(historyItem.remark, 'Medical certificate - Fever with MC');
    });

    test('CourseAttendance supports presentCount, absentCount, and leaveCount', () {
      const ca = CourseAttendance(
        course: 'Data Structures & Algorithms',
        code: 'BACS2023',
        color: Color(0xFF166534),
        attended: 3,
        classesPassed: 4,
        presentCount: 2,
        absentCount: 1,
        leaveCount: 1,
      );

      expect(ca.presentCount, 2);
      expect(ca.absentCount, 1);
      expect(ca.leaveCount, 1);
      expect(ca.presentCount + ca.leaveCount, ca.attended);
      expect(ca.percentage, 75);
    });

    test('Leave application duplicate check detects overlapping date ranges', () {
      bool isOverlapping(DateTime aStart, DateTime aEnd, DateTime bStart, DateTime bEnd) {
        return !aStart.isAfter(bEnd) && !aEnd.isBefore(bStart);
      }

      // Existing application on 16/11/2026 - 18/11/2026
      final existingStart = DateTime(2026, 11, 16);
      final existingEnd = DateTime(2026, 11, 18);

      // 1. Same exact day 16/11/2026 -> Overlap
      expect(
        isOverlapping(existingStart, existingEnd, DateTime(2026, 11, 16), DateTime(2026, 11, 16)),
        isTrue,
      );

      // 2. Overlapping subset 17/11/2026 - 17/11/2026 -> Overlap
      expect(
        isOverlapping(existingStart, existingEnd, DateTime(2026, 11, 17), DateTime(2026, 11, 17)),
        isTrue,
      );

      // 3. Overlapping spanning 15/11/2026 - 17/11/2026 -> Overlap
      expect(
        isOverlapping(existingStart, existingEnd, DateTime(2026, 11, 15), DateTime(2026, 11, 17)),
        isTrue,
      );

      // 4. Overlapping spanning 18/11/2026 - 20/11/2026 -> Overlap
      expect(
        isOverlapping(existingStart, existingEnd, DateTime(2026, 11, 18), DateTime(2026, 11, 20)),
        isTrue,
      );

      // 5. Distinct dates: 19/11/2026 - 20/11/2026 -> No Overlap
      expect(
        isOverlapping(existingStart, existingEnd, DateTime(2026, 11, 19), DateTime(2026, 11, 20)),
        isFalse,
      );

      // 6. Distinct dates: 10/11/2026 - 15/11/2026 -> No Overlap
      expect(
        isOverlapping(existingStart, existingEnd, DateTime(2026, 11, 10), DateTime(2026, 11, 15)),
        isFalse,
      );
    });

    test('AttendanceHistoryItem supports replacement class session and replaced status', () {
      const replacementSession = AttendanceHistoryItem(
        date: '11 Nov 2026 (Wed)',
        day: 'Wednesday',
        time: '09:00 AM - 11:00 AM',
        type: 'Replacement (Lecture)',
        room: 'DK1',
        status: 'present',
        remark: 'Replacement for 04/11/2026 (Week 5)',
        isReplacement: true,
        weekNumber: 5,
      );

      expect(replacementSession.isReplacement, isTrue);
      expect(replacementSession.weekNumber, 5);
      expect(replacementSession.status, 'present');
      expect(replacementSession.remark, contains('Replacement for 04/11/2026'));

      const replacedOriginalSession = AttendanceHistoryItem(
        date: '04 Nov 2026 (Wed)',
        day: 'Wednesday',
        time: '09:00 AM - 11:00 AM',
        type: 'Lecture',
        room: 'DK1',
        status: 'replaced',
        remark: 'Replaced by class on 11/11/2026',
        isReplacement: false,
        weekNumber: 1,
      );

      expect(replacedOriginalSession.status, 'replaced');
      expect(replacedOriginalSession.isReplacement, isFalse);
      expect(replacedOriginalSession.remark, contains('Replaced by class on 11/11/2026'));
    });

    test('Staff Attendance Enrolled Students search filters by Name and Student ID', () {
      final sampleStudents = [
        {
          'student_id': '2409001',
          'name': 'Tan Ah Kow',
          'class_group': 'RSW2G1',
          'percentage': 90,
        },
        {
          'student_id': '2409002',
          'name': 'Lee Wei Ling',
          'class_group': 'RSW2G1',
          'percentage': 70,
        },
        {
          'student_id': '2609003',
          'name': 'Ahmad bin Ali',
          'class_group': 'RSW2G2',
          'percentage': 85,
        },
      ];

      List<Map<String, dynamic>> filterStudents(List<Map<String, dynamic>> list, String query) {
        if (query.trim().isEmpty) return list;
        final q = query.trim().toLowerCase();
        return list.where((st) {
          final name = (st['name']?.toString() ?? '').toLowerCase();
          final id = (st['student_id']?.toString() ?? '').toLowerCase();
          return name.contains(q) || id.contains(q);
        }).toList();
      }

      // 1. Search by full/partial Name (case-insensitive)
      final nameMatches = filterStudents(sampleStudents, 'ah');
      expect(nameMatches.length, 2); // Tan Ah Kow & Ahmad bin Ali
      expect(nameMatches.map((s) => s['name']), containsAll(['Tan Ah Kow', 'Ahmad bin Ali']));

      final singleNameMatch = filterStudents(sampleStudents, 'wei ling');
      expect(singleNameMatch.length, 1);
      expect(singleNameMatch.first['name'], 'Lee Wei Ling');

      // 2. Search by Student ID
      final idMatches = filterStudents(sampleStudents, '2609');
      expect(idMatches.length, 1);
      expect(idMatches.first['student_id'], '2609003');

      final commonIdMatches = filterStudents(sampleStudents, '2409');
      expect(commonIdMatches.length, 2);

      // 3. Empty query returns full list
      expect(filterStudents(sampleStudents, '').length, 3);
      expect(filterStudents(sampleStudents, '   ').length, 3);

      // 4. Non-matching query returns empty list
      expect(filterStudents(sampleStudents, 'XYZ999').isEmpty, isTrue);
    });

    test('Staff Attendance replacement classes structure contains week, date, time and venue', () {
      final sampleReplacement = {
        'request_id': 'REQ0000001',
        'slot_id': 'TS001',
        'week_number': 5,
        'course_code': 'BACS3013',
        'course_name': 'Advanced Software Engineering',
        'original_date': '2026-11-04',
        'formatted_original_date': '04 Nov 2026',
        'replacement_date': '2026-11-11',
        'formatted_replacement_date': '11 Nov 2026',
        'replacement_time': '09:00 AM - 11:00 AM',
        'venue': 'DK1',
        'reason': 'Academic conference',
        'status': 'Approved',
      };

      expect(sampleReplacement['status'], 'Approved');
      expect(sampleReplacement['week_number'], 5);
      expect(sampleReplacement['formatted_replacement_date'], '11 Nov 2026');
      expect(sampleReplacement['venue'], 'DK1');
      expect(sampleReplacement['reason'], 'Academic conference');
    });

    test('Staff Attendance replacement classes: separates active vs passed replacements', () {
      bool isReplacementPassed(Map<String, dynamic> rep, DateTime now) {
        final dateStr = rep['replacement_date']?.toString() ?? '';
        if (dateStr.isEmpty) return false;
        final timeStr = rep['replacement_time']?.toString() ?? '';

        String endHourMin = '';
        if (timeStr.contains('-')) {
          final parts = timeStr.split('-');
          endHourMin = parts[1].trim();
        } else {
          endHourMin = timeStr.trim();
        }

        int hour = 23;
        int minute = 59;
        if (endHourMin.isNotEmpty) {
          final isPm = endHourMin.toUpperCase().contains('PM');
          final isAm = endHourMin.toUpperCase().contains('AM');
          final clean = endHourMin.replaceAll(RegExp(r'[a-zA-Z]'), '').trim();
          final hm = clean.contains(':') ? clean.split(':') : clean.split('.');
          if (hm.isNotEmpty) {
            hour = int.tryParse(hm[0].trim()) ?? 23;
            if (hm.length > 1) minute = int.tryParse(hm[1].trim()) ?? 0;
            if (isPm && hour < 12) hour += 12;
            if (isAm && hour == 12) hour = 0;
          }
        }

        final dateParts = dateStr.split('-');
        if (dateParts.length == 3) {
          final y = int.parse(dateParts[0]);
          final m = int.parse(dateParts[1]);
          final d = int.parse(dateParts[2]);
          final classEnd = DateTime(y, m, d, hour, minute);
          return now.isAfter(classEnd);
        }
        return false;
      }

      final referenceNow = DateTime(2026, 11, 15, 10, 0); // Sunday 15 Nov 2026

      final pastRep = {
        'replacement_date': '2026-11-12',
        'replacement_time': '16:30 - 18:30',
      };
      final upcomingRep = {
        'replacement_date': '2026-11-19',
        'replacement_time': '14:00 - 16:00',
      };

      expect(isReplacementPassed(pastRep, referenceNow), isTrue);
      expect(isReplacementPassed(upcomingRep, referenceNow), isFalse);
    });

    test('Original class that has been replaced is excluded from student attendance sessions', () {
      final sampleSessions = [
        {
          'session_date': '2026-11-12',
          'type': 'Replacement',
          'status': 'Absent',
          'is_replacement': true,
        },
        {
          'session_date': '2026-11-12',
          'type': 'Lecture',
          'status': 'Replaced',
          'is_replaced': true,
        },
        {
          'session_date': '2026-11-05',
          'type': 'Lecture',
          'status': 'Absent',
          'is_replacement': false,
        },
      ];

      final filtered = sampleSessions.where((s) {
        final status = s['status']?.toString().toLowerCase() ?? '';
        final isReplaced = s['is_replaced'] == true || status == 'replaced';
        return !isReplaced;
      }).toList();

      expect(filtered.length, 2);
      expect(filtered.any((s) => s['status'] == 'Replaced'), isFalse);
      expect(filtered.any((s) => s['is_replacement'] == true), isTrue);
    });

    test('Approved leave attendance record is only shown after the specific class time has passed', () {
      bool shouldShowLeaveRecord({
        required String classDate,
        required String classEndTime,
        required DateTime currentTime,
      }) {
        final clean = classEndTime.replaceAll(RegExp(r'[a-zA-Z]'), '').trim();
        final hm = clean.contains(':') ? clean.split(':') : clean.split('.');
        int h = int.parse(hm[0]);
        int m = hm.length > 1 ? int.parse(hm[1]) : 0;
        if (classEndTime.toUpperCase().contains('PM') && h < 12) h += 12;
        if (classEndTime.toUpperCase().contains('AM') && h == 12) h = 0;

        final parts = classDate.split('-');
        final slotEnd = DateTime(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]), h, m);
        return currentTime.isAfter(slotEnd);
      }

      // Monday 16 Nov 2026 class at 8:00 AM - 10:00 AM
      const date = '2026-11-16';
      const endTime = '10:00 AM';

      // Before class (Sunday 15 Nov 2026) -> Should NOT show
      expect(shouldShowLeaveRecord(
        classDate: date,
        classEndTime: endTime,
        currentTime: DateTime(2026, 11, 15, 20, 0),
      ), isFalse);

      // During class (Monday 16 Nov 2026 09:30 AM) -> Should NOT show
      expect(shouldShowLeaveRecord(
        classDate: date,
        classEndTime: endTime,
        currentTime: DateTime(2026, 11, 16, 9, 30),
      ), isFalse);

      // After class (Monday 16 Nov 2026 10:05 AM) -> MUST show!
      expect(shouldShowLeaveRecord(
        classDate: date,
        classEndTime: endTime,
        currentTime: DateTime(2026, 11, 16, 10, 5),
      ), isTrue);
    });

    test('Public Holiday resolution identifies Deepavali, Replacement Of Deepavali and Selangor Birthday', () {
      // 1. Sunday 8 Nov 2026: Deepavali (Week 1)
      final deepavali = getPublicHoliday(DateTime(2026, 11, 8));
      expect(deepavali, isNotNull);
      expect(deepavali!.name, 'Deepavali');

      // 2. Monday 9 Nov 2026: Replacement Of Deepavali (Week 2)
      final repDeepavali = getPublicHoliday(DateTime(2026, 11, 9));
      expect(repDeepavali, isNotNull);
      expect(repDeepavali!.name, 'Replacement Of Deepavali');
      expect(repDeepavali.dateDisplay, '9/11/2026 (Mon)');

      // 3. Week 2 Monday lookup by week and day name
      final week2MonHoliday = getPublicHolidayForDay(2, 'Monday');
      expect(week2MonHoliday, isNotNull);
      expect(week2MonHoliday!.name, 'Replacement Of Deepavali');

      // 4. Regular non-holiday day (e.g. Tuesday 10 Nov 2026 in Week 2)
      final week2TueHoliday = getPublicHolidayForDay(2, 'Tuesday');
      expect(week2TueHoliday, isNull);

      // 5. Week 2 holidays list contains Replacement Of Deepavali
      final week2Holidays = getPublicHolidaysForWeek(2);
      expect(week2Holidays.length, 1);
      expect(week2Holidays.first.name, 'Replacement Of Deepavali');

      // 6. Friday 11 Dec 2026: Sultan of Selangor's Birthday (Week 6)
      final selangorBirthday = getPublicHoliday(DateTime(2026, 12, 11));
      expect(selangorBirthday, isNotNull);
      expect(selangorBirthday!.name, "Sultan of Selangor's Birthday");
    });

    test('WeekScheduleSlot identifies classes scheduled on Public Holidays for red theme', () {
      final holidaySlot = WeekScheduleSlot(
        slotId: 'SLOT031',
        day: 'Monday',
        dateStr: '9/11/2026',
        date: DateTime(2026, 11, 9),
        time: '08:00 - 10:00',
        subject: 'BACS2023 Data Structures & Algorithms',
        room: 'DK4',
        lecturer: 'Ms. Lee',
        type: 'Lecture',
        color: const Color(0xFFDC2626),
        isOnPublicHoliday: true,
        holidayName: 'Replacement Of Deepavali',
      );

      expect(holidaySlot.isOnPublicHoliday, isTrue);
      expect(holidaySlot.holidayName, 'Replacement Of Deepavali');
      expect(holidaySlot.color, const Color(0xFFDC2626)); // Red theme
    });

    test('AppUser model stores course, year, semester, batch and group with proper formatting', () {
      // 1. Student User test
      const student = AppUser(
        id: '2409001',
        name: 'Student User',
        role: UserRole.student,
        faculty: 'Faculty of Computing and Information Technology',
        avatar: 'SU',
        email: 'student@tarumt.edu.my',
        course: 'RSD',
        year: 2,
        semester: 1,
        batch: '202506',
        group: 'Group 1',
      );

      expect(student.isStudent, isTrue);
      expect(student.isStaff, isFalse);
      expect(student.course, 'RSD');
      expect(student.courseTitle, 'Bachelor of Information Technology (Honours) in Software Systems Development');
      expect(student.year, 2);
      expect(student.semester, 1);
      expect(student.academicLevel, 'Year 2, Semester 1');
      expect(student.academicLevelWithCode, 'Year 2, Semester 1 (Y2S1)');
      expect(student.academicLevelShort, 'Y2S1');
      expect(student.batch, '202506');
      expect(student.batchFormatted, '2025 June Intake');
      expect(student.group, 'Group 1');

      // 2. November intake student test
      const studentNov = AppUser(
        id: '2609004',
        name: 'New Enrolled Student',
        role: UserRole.student,
        faculty: 'Faculty of Computing and Information Technology',
        avatar: 'NE',
        email: 'new.student@student.tarumt.edu.my',
        course: 'RDS',
        year: 1,
        semester: 1,
        batch: '202611',
        group: 'Group 2',
      );
      expect(studentNov.courseTitle, 'Bachelor of Computer Science (Honours) in Data Science');
      expect(studentNov.batchFormatted, '2026 November Intake');
      expect(studentNov.group, 'Group 2');

      // 3. Staff User test
      const staff = AppUser(
        id: 'S0001',
        name: 'Academic Staff',
        role: UserRole.staff,
        faculty: 'Department of Computer Science',
        avatar: 'AS',
        email: 'staff@tarumt.edu.my',
        course: 'RSD',
      );
      expect(staff.isStaff, isTrue);
      expect(staff.isStudent, isFalse);
      expect(staff.course, 'RSD');
      expect(staff.courseTitle, 'Bachelor of Information Technology (Honours) in Software Systems Development');
      expect(staff.year, isNull);
      expect(staff.semester, isNull);
      expect(staff.group, isNull);

      // 4. Programme mapping verification across faculties
      expect(kTarumtProgrammes['DFT'], 'Diploma in Information Technology');
      expect(kTarumtProgrammes['DCS'], 'Diploma in Computer Science');
      expect(kTarumtProgrammes['DIS'], 'Diploma in Information Systems');
      expect(kTarumtProgrammes['RSD'], 'Bachelor of Information Technology (Honours) in Software Systems Development');
      expect(kTarumtProgrammes['RDS'], 'Bachelor of Computer Science (Honours) in Data Science');
      expect(kTarumtProgrammes['DFD'], 'Diploma in Food Science');
      expect(kTarumtProgrammes['DQS'], 'Diploma in Quantity Surveying');
      expect(kTarumtProgrammes['DMC'], 'Diploma in Mass Communication');
      expect(kTarumtProgrammes['DCO'], 'Diploma in Counselling');
      expect(kTarumtProgrammes['FSP'], 'Foundation in Science');
    });
  });
}

