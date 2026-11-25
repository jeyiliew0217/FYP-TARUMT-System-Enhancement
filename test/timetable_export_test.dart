import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/replacement_application.dart';
import 'package:tarumt_portal_1/models/timetable_slot.dart';
import 'package:tarumt_portal_1/services/timetable_export_service.dart';

void main() {
  group('TimetableExportService Tests', () {
    const studentUser = AppUser(
      id: '2409001',
      name: 'Alex Tan',
      role: UserRole.student,
      faculty: 'Faculty of Computing and Information Technology',
      avatar: 'AT',
    );

    final regularTimetable = <String, List<TimetableSlot>>{
      'Monday': [
        const TimetableSlot(
          slotId: 'SLOT001',
          time: '08:00 - 10:00',
          subject: 'BACS3013 Advanced Software Engineering',
          room: 'DK4',
          lecturer: 'Academic Staff',
          type: 'Lecture',
          color: Color(0xFF7C3AED),
          classGroup: 'RSW2G1',
        ),
      ],
      'Tuesday': [],
      'Wednesday': [
        const TimetableSlot(
          slotId: 'SLOT002',
          time: '10:00 - 12:00',
          subject: 'BACS2044 Enterprise Systems Architecture',
          room: 'DK2',
          lecturer: 'Academic Staff',
          type: 'Tutorial',
          color: Color(0xFF1D4ED8),
          classGroup: 'RSW2G1',
        ),
      ],
      'Thursday': [],
      'Friday': [],
      'Saturday': [],
      'Sunday': [],
    };

    test('resolveWeekSchedule handles normal slots without replacements', () {
      final schedule = TimetableExportService.resolveWeekSchedule(
        week: 1,
        userTimetable: regularTimetable,
        replacements: [],
        user: studentUser,
      );

      expect(schedule.length, 7);
      final monday = schedule.firstWhere((d) => d.day == 'Monday');
      expect(monday.slots.length, 1);
      expect(monday.slots.first.subject, 'BACS3013 Advanced Software Engineering');
      expect(monday.slots.first.isReplacement, false);
      expect(monday.slots.first.isOriginalReplaced, false);
    });

    test('resolveWeekSchedule incorporates approved replacement class into current week', () {
      // Current week 1 starts on 2026-11-02 (Mon) and ends on 2026-11-08 (Sun)
      // Suppose an approved replacement class is scheduled on Saturday 2026-11-07
      final replacements = [
        const ReplacementApplication(
          id: 'REQ-TEST-1',
          slotId: 'SLOT016',
          weekNumber: 1,
          course: 'BACS3013 Advanced Software Engineering',
          origDate: 'Saturday (10:00 - 12:00)',
          origTime: '10:00 - 12:00',
          classType: 'Practical',
          group: 'RSW2G1',
          reason: 'Faculty Symposium attendance',
          replacementDate: '2026-11-07',
          replacementTime: '14:00 - 16:00',
          venue: 'DKZ',
          status: 'Approved',
        ),
      ];

      final schedule = TimetableExportService.resolveWeekSchedule(
        week: 1,
        userTimetable: regularTimetable,
        replacements: replacements,
        user: studentUser,
      );

      final saturday = schedule.firstWhere((d) => d.day == 'Saturday');
      expect(saturday.slots.length, 1);
      expect(saturday.slots.first.isReplacement, true);
      expect(saturday.slots.first.room, 'DKZ');
      expect(saturday.slots.first.time, '14:00 - 16:00');
      expect(saturday.slots.first.replacementStatus, 'Approved');
    });

    test('resolveWeekSchedule removes original slot on approved replacement and adds replacement session', () {
      // SLOT001 on Monday was replaced
      final replacements = [
        const ReplacementApplication(
          id: 'REQ-TEST-2',
          slotId: 'SLOT001',
          weekNumber: 1,
          origWeek: 'Week 1',
          course: 'BACS3013 Advanced Software Engineering',
          origDate: 'Monday (08:00 - 10:00)',
          origTime: '08:00 - 10:00',
          classType: 'Lecture',
          group: 'RSW2G1',
          reason: 'Medical Leave',
          replacementDate: '2026-11-14', // Scheduled Saturday in Week 2
          replacementTime: '10:00 - 12:00',
          venue: 'DK4',
          status: 'Approved',
        ),
      ];

      final scheduleWeek1 = TimetableExportService.resolveWeekSchedule(
        week: 1,
        userTimetable: regularTimetable,
        replacements: replacements,
        user: studentUser,
      );

      // The original session has disappeared for that Monday
      final monday = scheduleWeek1.firstWhere((d) => d.day == 'Monday');
      expect(monday.slots.isEmpty, true);

      // On Week 2 Saturday (2026-11-14), the approved replacement session appears
      final scheduleWeek2 = TimetableExportService.resolveWeekSchedule(
        week: 2,
        userTimetable: regularTimetable,
        replacements: replacements,
        user: studentUser,
      );
      final saturday = scheduleWeek2.firstWhere((d) => d.day == 'Saturday');
      expect(saturday.slots.any((s) => s.isReplacement && s.time == '10:00 - 12:00'), true);
    });

    test('generateIcsContent generates valid RFC 5545 calendar', () {
      final schedule = TimetableExportService.resolveWeekSchedule(
        week: 1,
        userTimetable: regularTimetable,
        replacements: [],
        user: studentUser,
      );

      final ics = TimetableExportService.generateIcsContent(
        week: 1,
        schedule: schedule,
        user: studentUser,
      );

      expect(ics, startsWith('BEGIN:VCALENDAR'));
      expect(ics, contains('VERSION:2.0'));
      expect(ics, contains('PRODID:-//TAR UMT//Timetable Portal//EN'));
      expect(ics, contains('BEGIN:VEVENT'));
      expect(ics, contains('SUMMARY:BACS3013 Advanced Software Engineering (Lecture)'));
      expect(ics, contains('LOCATION:DK4'));
      expect(ics.trim(), endsWith('END:VCALENDAR'));
    });

    test('generateHtmlContent generates full document with print styling and user metadata', () {
      final schedule = TimetableExportService.resolveWeekSchedule(
        week: 1,
        userTimetable: regularTimetable,
        replacements: [],
        user: studentUser,
      );

      final html = TimetableExportService.generateHtmlContent(
        week: 1,
        schedule: schedule,
        user: studentUser,
      );

      expect(html, contains('<!DOCTYPE html>'));
      expect(html, contains('TAR UMT Academic Timetable'));
      expect(html, contains('Alex Tan'));
      expect(html, contains('2409001'));
      expect(html, contains('@media print'));
      expect(html, contains('window.print()'));
    });

    test('generateCsvContent outputs valid CSV rows', () {
      final schedule = TimetableExportService.resolveWeekSchedule(
        week: 1,
        userTimetable: regularTimetable,
        replacements: [],
        user: studentUser,
      );

      final csv = TimetableExportService.generateCsvContent(
        week: 1,
        schedule: schedule,
        user: studentUser,
      );

      expect(csv, contains('Week,Day,Date,Time,Subject,Type,Venue,Lecturer,Class Group,Is Replacement,Status,Notes'));
      expect(csv, contains('BACS3013 Advanced Software Engineering'));
      expect(csv, contains('DK4'));
    });

    test('generatePdfBytes produces valid PDF with official graphic logo and essential grid cell fields', () {
      final schedule = TimetableExportService.resolveWeekSchedule(
        week: 1,
        userTimetable: regularTimetable,
        replacements: [],
        user: studentUser,
      );

      final pdfBytes = TimetableExportService.generatePdfBytes(
        week: 1,
        schedule: schedule,
        user: studentUser,
      );

      expect(pdfBytes.isNotEmpty, true);
      final pdfString = String.fromCharCodes(pdfBytes);
      expect(pdfString.startsWith('%PDF-1.4'), true);
      expect(pdfString.contains('%%EOF'), true);

      // Verify the official graphic logo is embedded and drawn via /Im1 Do
      expect(pdfString.contains('/Im1 Do'), true);
      expect(pdfString.contains('/XObject << /Im1 7 0 R >>'), true);
      expect(pdfString.contains('/Type /XObject /Subtype /Image /Width 709 /Height 207'), true);

      // Verify the 4 essential fields are rendered in the timetable grid
      expect(pdfString.contains('BACS3013(L)'), true);
      expect(pdfString.contains('DK4'), true);
      expect(pdfString.contains('Academic Staff'), true);
      expect(pdfString.contains('8AM-10AM'), true);

      // Verify removal of 'Session' count and '* Rep Class' from day column
      expect(pdfString.contains('* Rep Class'), false);
      expect(pdfString.contains('Session'), false);

      // Verify PDF metadata title and viewer preferences
      expect(pdfString.contains('/Title (Timetable_Week1_2409001)'), true);
      expect(pdfString.contains('/DisplayDocTitle true'), true);
      expect(pdfString.contains('/Info 8 0 R'), true);
    });

    test('generatePdfBytes produces red grid cells for replacement classes', () {
      final replacements = [
        const ReplacementApplication(
          id: 'REQ-TEST-RED',
          slotId: 'SLOT016',
          weekNumber: 1,
          course: 'BACS3013 Advanced Software Engineering',
          origDate: 'Saturday (10:00 - 12:00)',
          origTime: '10:00 - 12:00',
          classType: 'Lecture',
          group: 'RSW2G1',
          reason: 'Faculty Symposium',
          replacementDate: '2026-11-07',
          replacementTime: '14:00 - 16:00',
          venue: 'DKZ',
          status: 'Approved',
        ),
      ];

      final schedule = TimetableExportService.resolveWeekSchedule(
        week: 1,
        userTimetable: regularTimetable,
        replacements: replacements,
        user: studentUser,
      );

      final pdfBytes = TimetableExportService.generatePdfBytes(
        week: 1,
        schedule: schedule,
        user: studentUser,
      );

      final pdfString = String.fromCharCodes(pdfBytes);
      // Red fill #FEE2E2 and red stroke #DC2626
      expect(pdfString.contains('0.996 0.886 0.886 rg'), true);
      expect(pdfString.contains('0.863 0.149 0.149 RG'), true);
      expect(pdfString.contains('* Rep Class'), false);
    });

    test('formatClassTimeRange converts 24-hour time ranges to 12-hour clock format', () {
      expect(TimetableExportService.formatClassTimeRange('13.00-14.00'), '1PM-2PM');
      expect(TimetableExportService.formatClassTimeRange('13:00 - 14:00'), '1PM-2PM');
      expect(TimetableExportService.formatClassTimeRange('09:00 - 11:00'), '9AM-11AM');
      expect(TimetableExportService.formatClassTimeRange('10:00 - 12:00'), '10AM-12PM');
      expect(TimetableExportService.formatClassTimeRange('11:00 - 13:00'), '11AM-1PM');
      expect(TimetableExportService.formatClassTimeRange('14:00 - 16:00'), '2PM-4PM');
      expect(TimetableExportService.formatClassTimeRange('08:30 - 10:30'), '8.30AM-10.30AM');
      expect(TimetableExportService.formatClassTimeRange('11:30 - 13:30'), '11.30AM-1.30PM');
      expect(TimetableExportService.formatClassTimeRange('12:00 - 14:00'), '12PM-2PM');
      expect(TimetableExportService.formatClassTimeRange('9AM-11AM'), '9AM-11AM');
      expect(TimetableExportService.formatClassTimeRange('13:00'), '1PM');
      expect(TimetableExportService.formatClassTimeRange(''), '');
    });
  });
}
