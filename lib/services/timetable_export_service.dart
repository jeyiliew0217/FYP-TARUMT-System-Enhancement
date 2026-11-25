import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/replacement_application.dart';
import 'package:tarumt_portal_1/models/timetable_slot.dart';
import 'package:tarumt_portal_1/utils/academic_calendar.dart';
import 'package:tarumt_portal_1/utils/pdf_viewer/pdf_viewer.dart';
import 'package:tarumt_portal_1/utils/tarumt_logo_bytes.dart';

class WeekScheduleSlot {
  final String? slotId;
  final String day;
  final String dateStr;
  final DateTime date;
  final String time;
  final String subject;
  final String room;
  final String lecturer;
  final String type;
  final Color color;
  final String? classGroup;
  final bool isReplacement;
  final String? replacementStatus;
  final bool isOriginalReplaced;
  final String? replacementNote;
  final bool isOnPublicHoliday;
  final String? holidayName;

  const WeekScheduleSlot({
    this.slotId,
    required this.day,
    required this.dateStr,
    required this.date,
    required this.time,
    required this.subject,
    required this.room,
    required this.lecturer,
    required this.type,
    required this.color,
    this.classGroup,
    this.isReplacement = false,
    this.replacementStatus,
    this.isOriginalReplaced = false,
    this.replacementNote,
    this.isOnPublicHoliday = false,
    this.holidayName,
  });
}

class WeekDaySchedule {
  final String day;
  final DateTime date;
  final String dateStr;
  final List<WeekScheduleSlot> slots;
  final PublicHoliday? holiday;

  const WeekDaySchedule({
    required this.day,
    required this.date,
    required this.dateStr,
    required this.slots,
    this.holiday,
  });
}

class ExportSaveResult {
  final bool success;
  final String? savedPath;
  final String fileName;
  final String? errorMessage;
  final String content;
  final Uint8List? byteData;

  const ExportSaveResult({
    required this.success,
    this.savedPath,
    required this.fileName,
    this.errorMessage,
    this.content = '',
    this.byteData,
  });
}

class TimetableExportService {
  /// Resolves the comprehensive timetable schedule for a given academic week,
  /// integrating regular slots and approved/scheduled replacement classes.
  static List<WeekDaySchedule> resolveWeekSchedule({
    required int week,
    required Map<String, List<TimetableSlot>> userTimetable,
    required List<ReplacementApplication> replacements,
    required AppUser user,
  }) {
    final startOfWeek = DateTime(
      kSemesterStartDate.year,
      kSemesterStartDate.month,
      kSemesterStartDate.day,
    ).add(Duration(days: (week - 1) * 7));

    final List<WeekDaySchedule> result = [];

    for (int i = 0; i < kWeekDays.length; i++) {
      final day = kWeekDays[i];
      final dayDate = startOfWeek.add(Duration(days: i));
      final dateStr = DateFormat('d/M/yyyy').format(dayDate);
      final holiday = getPublicHoliday(dayDate);
      final daySlots = <WeekScheduleSlot>[];

      // 1. Regular slots for this day
      final regularList = userTimetable[day] ?? [];
      for (final slot in regularList) {
        // Check if this regular slot was replaced by an approved replacement in this week
        ReplacementApplication? matchedRep;
        for (final rep in replacements) {
          final isApproved = rep.status.trim().toLowerCase() == 'approved';
          if (!isApproved) continue;

          final repWeek = rep.weekNumber;
          final origWeekStr = rep.origWeek ?? '';
          final matchesWeek = (repWeek == week) || origWeekStr.contains('Week $week');
          if (!matchesWeek) continue;

          final matchesSlotId = (rep.slotId != null && rep.slotId == slot.slotId);
          final matchesSubject = rep.course.toLowerCase().contains(slot.subject.toLowerCase().split(' ').first);
          final matchesTime = rep.origTime.trim() == slot.time.trim();
          bool matchesDay = rep.origDate.toLowerCase().contains(day.toLowerCase());
          if (!matchesDay) {
            final parsedOrig = parseDate(rep.origDate);
            if (parsedOrig != null && parsedOrig.weekday == dayDate.weekday) {
              matchesDay = true;
            }
          }

          if (matchesSlotId || (matchesSubject && matchesTime && matchesDay)) {
            matchedRep = rep;
            break;
          }
        }

        if (matchedRep != null) {
          // For the approved application, the original session disappears on the timetable
          // for both students and staff involved for that specific day.
          continue;
        } else {
          daySlots.add(WeekScheduleSlot(
            slotId: slot.slotId,
            day: day,
            dateStr: dateStr,
            date: dayDate,
            time: slot.time,
            subject: slot.subject,
            room: slot.room,
            lecturer: slot.lecturer,
            type: slot.type,
            color: slot.color,
            classGroup: slot.classGroup,
            isOriginalReplaced: false,
            isOnPublicHoliday: holiday != null,
            holidayName: holiday?.name,
          ));
        }
      }

      // 2. Approved replacement classes taking place on this specific day
      for (final rep in replacements) {
        final isApproved = rep.status.trim().toLowerCase() == 'approved';
        // Only approved proposed replacement sessions appear on the timetable
        if (!isApproved) continue;

        final repDate = parseDate(rep.replacementDate);
        if (repDate == null) continue;

        final isSameDay = repDate.year == dayDate.year &&
            repDate.month == dayDate.month &&
            repDate.day == dayDate.day;

        if (isSameDay) {
          // If viewing as a student, ensure student is enrolled in this course or slot
          if (user.isStudent) {
            if (userTimetable.isEmpty) continue;
            final enrolledCourses = userTimetable.values
                .expand((slots) => slots)
                .map((s) => s.subject.split(' ').first.trim().toUpperCase())
                .toSet();
            final enrolledSlotIds = userTimetable.values
                .expand((slots) => slots)
                .map((s) => s.slotId)
                .where((id) => id != null && id.isNotEmpty)
                .toSet();

            final repCourseCode = (rep.courseCode != null && rep.courseCode!.trim().isNotEmpty)
                ? rep.courseCode!.trim().toUpperCase()
                : rep.course.split(' ').first.trim().toUpperCase();

            final hasSlotId = rep.slotId != null && rep.slotId!.trim().isNotEmpty;
            final isEnrolled = hasSlotId
                ? enrolledSlotIds.contains(rep.slotId!.trim())
                : enrolledCourses.contains(repCourseCode);
            if (!isEnrolled) continue;
          } else if (user.isStaff) {
            final staffSlotIds = userTimetable.values
                .expand((slots) => slots)
                .map((s) => s.slotId)
                .where((id) => id != null && id.isNotEmpty)
                .toSet();
            final slotMatches = rep.slotId != null && staffSlotIds.contains(rep.slotId!.trim());
            final staffNameMatches = rep.staffName != null &&
                (user.name.trim().toLowerCase().contains(rep.staffName!.trim().toLowerCase()) ||
                 rep.staffName!.trim().toLowerCase().contains(user.name.trim().toLowerCase()));
            if (!slotMatches && !staffNameMatches) continue;
          }

          daySlots.add(WeekScheduleSlot(
            slotId: rep.slotId,
            day: day,
            dateStr: dateStr,
            date: dayDate,
            time: rep.replacementTime,
            subject: rep.course,
            room: rep.venue,
            lecturer: rep.staffName ?? (user.isStaff ? user.name : 'Academic Staff'),
            type: (rep.classType.isNotEmpty && rep.classType != 'Class' && rep.classType != 'Replacement Class') ? rep.classType : 'Lecture',
            color: const Color(0xFFD97706), // Amber badge for replacement
            classGroup: rep.group,
            isReplacement: true,
            replacementStatus: rep.status,
            replacementNote: 'Approved Replacement: Original ${rep.origDate} (${rep.origTime}) · Venue: ${rep.venue}',
            isOnPublicHoliday: holiday != null,
            holidayName: holiday?.name,
          ));
        }
      }

      // Sort slots chronologically by start time
      daySlots.sort((a, b) => getStartMinutes(a.time).compareTo(getStartMinutes(b.time)));

      result.add(WeekDaySchedule(
        day: day,
        date: dayDate,
        dateStr: dateStr,
        slots: daySlots,
        holiday: holiday,
      ));
    }

    return result;
  }

  /// Parses various date formats like 'YYYY-MM-DD', 'YYYY-M-D', 'D/M/YYYY'
  static DateTime? parseDate(String dateStr) {
    final clean = dateStr.trim();
    if (clean.isEmpty) return null;

    try {
      final parts = clean.split(RegExp(r'[-/]'));
      if (parts.length == 3) {
        if (parts[0].length == 4) {
          return DateTime(
            int.parse(parts[0]),
            int.parse(parts[1]),
            int.parse(parts[2]),
          );
        } else if (parts[2].length == 4) {
          return DateTime(
            int.parse(parts[2]),
            int.parse(parts[1]),
            int.parse(parts[0]),
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// Extracts start minutes from time string (e.g. '08:00 - 10:00' -> 480)
  static int getStartMinutes(String timeStr) {
    try {
      final upper = timeStr.toUpperCase();
      final hasExplicitAm = upper.contains('AM');
      final hasExplicitPm = upper.contains('PM');
      final match = RegExp(r'(\d{1,2})[:.](\d{2})').firstMatch(timeStr);
      if (match != null) {
        final rawHourStr = match.group(1)!;
        int hour = int.parse(rawHourStr);
        final minute = int.parse(match.group(2)!);
        final hasLeadingZero = rawHourStr.length == 2 && rawHourStr.startsWith('0');
        if (!hasExplicitAm && !hasExplicitPm && !hasLeadingZero && hour >= 1 && hour <= 5) {
          hour += 12;
        } else if (hasExplicitPm && hour < 12) {
          hour += 12;
        } else if (hasExplicitAm && hour == 12) {
          hour = 0;
        }
        return hour * 60 + minute;
      }
      final singleHourMatch = RegExp(r'(?:^|[^\d])(\d{1,2})(?=[^\d]|$)').firstMatch(timeStr);
      if (singleHourMatch != null) {
        final rawHourStr = singleHourMatch.group(1)!;
        int hour = int.parse(rawHourStr);
        final hasLeadingZero = rawHourStr.length == 2 && rawHourStr.startsWith('0');
        if (!hasExplicitAm && !hasExplicitPm && !hasLeadingZero && hour >= 1 && hour <= 5) {
          hour += 12;
        } else if (hasExplicitPm && hour < 12) {
          hour += 12;
        } else if (hasExplicitAm && hour == 12) {
          hour = 0;
        }
        return hour * 60;
      }
    } catch (_) {}
    return 0;
  }

  /// Extracts end minutes from time string (e.g. '08:00 - 10:00' -> 600)
  static int getEndMinutes(String timeStr, int startMinutes) {
    try {
      final upper = timeStr.toUpperCase();
      final hasExplicitAm = upper.contains('AM');
      final hasExplicitPm = upper.contains('PM');
      final matches = RegExp(r'(\d{1,2})[:.](\d{2})').allMatches(timeStr).toList();
      if (matches.length >= 2) {
        final rawHourStr = matches[1].group(1)!;
        int hour = int.parse(rawHourStr);
        final minute = int.parse(matches[1].group(2)!);
        final hasLeadingZero = rawHourStr.length == 2 && rawHourStr.startsWith('0');
        if (!hasExplicitAm && !hasExplicitPm && !hasLeadingZero && hour >= 1 && hour <= 5) {
          hour += 12;
        } else if (hasExplicitPm && hour < 12) {
          hour += 12;
        } else if (hasExplicitAm && hour == 12) {
          hour = 0;
        }
        return hour * 60 + minute;
      }
      final singleHourMatches = RegExp(r'(?:^|[^\d])(\d{1,2})(?=[^\d]|$)').allMatches(timeStr).toList();
      if (singleHourMatches.length >= 2) {
        final rawHourStr = singleHourMatches[1].group(1)!;
        int hour = int.parse(rawHourStr);
        final hasLeadingZero = rawHourStr.length == 2 && rawHourStr.startsWith('0');
        if (!hasExplicitAm && !hasExplicitPm && !hasLeadingZero && hour >= 1 && hour <= 5) {
          hour += 12;
        } else if (hasExplicitPm && hour < 12) {
          hour += 12;
        } else if (hasExplicitAm && hour == 12) {
          hour = 0;
        }
        return hour * 60;
      }
    } catch (_) {}
    return startMinutes + 120; // default 2 hours
  }

  /// Extracts course code and appends class type abbreviation in parentheses.
  /// (e.g. 'BACS3013 Advanced Software Engineering', 'Lecture' -> 'BACS3013(L)')
  static String extractCourseCodeWithType(String subject, String type) {
    String code = '';
    final match = RegExp(r'\b([A-Za-z]{3,4}\d{4})\b').firstMatch(subject);
    if (match != null) {
      code = match.group(1)!.toUpperCase();
    } else {
      final parts = subject.trim().split(RegExp(r'\s+'));
      code = parts.isNotEmpty ? parts[0].toUpperCase() : subject.toUpperCase();
    }

    String typeLetter = 'L';
    final lower = type.trim().toLowerCase();
    if (lower.startsWith('p') || lower.contains('lab') || lower.contains('prac')) {
      typeLetter = 'P';
    } else if (lower.startsWith('t') || lower.contains('tut')) {
      typeLetter = 'T';
    } else if (lower.startsWith('l') || lower.contains('lec')) {
      typeLetter = 'L';
    }

    return '$code($typeLetter)';
  }

  /// Formats class time range to concise readable 12-hour clock time without spaces.
  /// (e.g. '13.00-14.00' -> '1PM-2PM', '09:00 - 11:00' -> '9AM-11AM', '08:30 - 10:30' -> '8.30AM-10.30AM')
  static String formatClassTimeRange(String timeStr) {
    final trimmed = timeStr.trim();
    if (trimmed.isEmpty) return '';

    // If already in 12-hour format like 8PM-10PM or 11AM-1PM, return cleanly without re-parsing
    if (RegExp(r'^\d{1,2}(\.\d{2})?(AM|PM)\s*[-–]\s*\d{1,2}(\.\d{2})?(AM|PM)$', caseSensitive: false).hasMatch(trimmed)) {
      return trimmed.replaceAll(' ', '');
    }

    String fmt(int m) {
      final h = m ~/ 60;
      final min = m % 60;
      final ampm = (h < 12 || h >= 24) ? 'AM' : 'PM';
      int h12 = h <= 12 ? h : h - 12;
      if (h12 == 0) h12 = 12;
      if (h12 > 12) h12 = h12 % 12;
      return min == 0 ? '$h12$ampm' : '$h12.${min.toString().padLeft(2, '0')}$ampm';
    }

    final hasRange = trimmed.contains('-') || trimmed.contains('–') || trimmed.contains('to');
    final startMin = getStartMinutes(trimmed);
    if (!hasRange) {
      return fmt(startMin);
    }

    final endMin = getEndMinutes(trimmed, startMin);
    return '${fmt(startMin)}-${fmt(endMin)}';
  }

  /// Estimates standard Helvetica font character width in points for layout and centering
  static double estimateCharWidth(int charCode, double fontSize, bool isBold) {
    double units = isBold ? 600 : 556;
    if (charCode == 32) { // space
      units = 278;
    } else if (charCode >= 48 && charCode <= 57) { // 0-9
      units = isBold ? 600 : 556;
    } else if (charCode == 40 || charCode == 41 || charCode == 45) { // ( ) -
      units = isBold ? 380 : 333;
    } else if (charCode == 46 || charCode == 58 || charCode == 44 || charCode == 59) { // . : , ;
      units = 278;
    } else if (charCode >= 65 && charCode <= 90) { // A-Z
      if (charCode == 77 || charCode == 87) { // M, W
        units = isBold ? 950 : 889;
      } else if (charCode == 73) { // I
        units = isBold ? 333 : 278;
      } else {
        units = isBold ? 722 : 667;
      }
    } else if (charCode >= 97 && charCode <= 122) { // a-z
      if (charCode == 109 || charCode == 119) { // m, w
        units = isBold ? 833 : 778;
      } else if (charCode == 105 || charCode == 106 || charCode == 108) { // i, j, l
        units = isBold ? 278 : 222;
      } else if (charCode == 102 || charCode == 114 || charCode == 116) { // f, r, t
        units = isBold ? 380 : 333;
      } else {
        units = isBold ? 580 : 500;
      }
    }
    return fontSize * (units / 1000.0);
  }

  /// Measures exact text width for centering inside grid cell
  static double measureTextWidth(String text, double fontSize, bool isBold) {
    double total = 0.0;
    for (int i = 0; i < text.length; i++) {
      total += estimateCharWidth(text.codeUnitAt(i), fontSize, isBold);
    }
    return total;
  }

  /// Wraps a field into multiple lines if too long to fit the grid cell width
  static List<String> wrapFieldToLines(String text, double maxWidth, double fontSize, bool isBold) {
    final clean = text.trim();
    if (clean.isEmpty) return [];

    if (measureTextWidth(clean, fontSize, isBold) <= maxWidth) {
      return [clean];
    }

    // Try word-by-word wrapping
    final words = clean.split(RegExp(r'\s+'));
    if (words.length > 1) {
      final List<String> lines = [];
      String cur = words[0];
      for (int i = 1; i < words.length; i++) {
        final test = '$cur ${words[i]}';
        if (measureTextWidth(test, fontSize, isBold) <= maxWidth) {
          cur = test;
        } else {
          lines.add(cur);
          cur = words[i];
        }
      }
      lines.add(cur);
      if (lines.every((l) => measureTextWidth(l, fontSize, isBold) <= maxWidth)) {
        return lines;
      }
    }

    // Split at hyphen if present (e.g. 8.30AM-10.30AM)
    if (clean.contains('-')) {
      final parts = clean.split('-');
      if (parts.length >= 2) {
        final p1 = '${parts[0]}-';
        final p2 = parts.sublist(1).join('-');
        if (measureTextWidth(p1, fontSize, isBold) <= maxWidth &&
            measureTextWidth(p2, fontSize, isBold) <= maxWidth) {
          return [p1, p2];
        }
      }
    }

    // Character-level break if single word is too long
    final List<String> result = [];
    String curChunk = '';
    for (int i = 0; i < clean.length; i++) {
      final char = clean[i];
      if (measureTextWidth('$curChunk$char', fontSize, isBold) <= maxWidth) {
        curChunk += char;
      } else {
        if (curChunk.isNotEmpty) result.add(curChunk);
        curChunk = char;
      }
    }
    if (curChunk.isNotEmpty) result.add(curChunk);
    return result;
  }

  /// Generates RFC 5545 iCalendar (.ics) format
  static String generateIcsContent({
    required int week,
    required List<WeekDaySchedule> schedule,
    required AppUser user,
  }) {
    final buffer = StringBuffer();
    final now = DateTime.now().toUtc();
    final stampStr = DateFormat("yyyyMMdd'T'HHmmss'Z'").format(now);
    final weekRange = getWeekDateRange(week);

    buffer.writeln('BEGIN:VCALENDAR');
    buffer.writeln('VERSION:2.0');
    buffer.writeln('PRODID:-//TAR UMT//Timetable Portal//EN');
    buffer.writeln('CALSCALE:GREGORIAN');
    buffer.writeln('METHOD:PUBLISH');
    buffer.writeln('X-WR-CALNAME:TAR UMT Timetable - Week $week');
    buffer.writeln('X-WR-TIMEZONE:Asia/Kuala_Lumpur');
    buffer.writeln('X-WR-CALDESC:TAR UMT Academic Timetable for Week $week ($weekRange)');

    int eventCounter = 1;
    for (final daySchedule in schedule) {
      for (final slot in daySchedule.slots) {
        // Skip classes that were cancelled/replaced so calendar doesn't have duplicate or false alarms
        if (slot.isOriginalReplaced) continue;

        final startMin = getStartMinutes(slot.time);
        final endMin = getEndMinutes(slot.time, startMin);

        final startDt = DateTime(
          daySchedule.date.year,
          daySchedule.date.month,
          daySchedule.date.day,
          startMin ~/ 60,
          startMin % 60,
        );
        final endDt = DateTime(
          daySchedule.date.year,
          daySchedule.date.month,
          daySchedule.date.day,
          endMin ~/ 60,
          endMin % 60,
        );

        final dtStartStr = DateFormat("yyyyMMdd'T'HHmmss").format(startDt);
        final dtEndStr = DateFormat("yyyyMMdd'T'HHmmss").format(endDt);

        final uid = 'tarumt-w$week-${slot.day.toLowerCase()}-${eventCounter++}-${now.millisecondsSinceEpoch}@tarumt.edu.my';

        final summary = slot.isReplacement
            ? '⭐ [REPLACEMENT] ${slot.subject} (${slot.type})'
            : '${slot.subject} (${slot.type})';

        final descLines = <String>[];
        if (slot.isReplacement) {
          descLines.add('STATUS: REPLACEMENT CLASS (${slot.replacementStatus ?? "Approved"})');
          if (slot.replacementNote != null) descLines.add('Note: ${slot.replacementNote}');
        }
        descLines.add('Venue: ${slot.room}');
        descLines.add('Lecturer/Staff: ${slot.lecturer}');
        if (slot.classGroup != null) descLines.add('Class Group: ${slot.classGroup}');
        descLines.add('Student/Staff: ${user.name} (${user.id})');
        descLines.add('Week: $week of $kTotalSemesterWeeks ($weekRange)');

        final desc = descLines.join('\\n');

        buffer.writeln('BEGIN:VEVENT');
        buffer.writeln('UID:$uid');
        buffer.writeln('DTSTAMP:$stampStr');
        buffer.writeln('DTSTART;TZID=Asia/Kuala_Lumpur:$dtStartStr');
        buffer.writeln('DTEND;TZID=Asia/Kuala_Lumpur:$dtEndStr');
        buffer.writeln('SUMMARY:$summary');
        buffer.writeln('LOCATION:${slot.room}');
        buffer.writeln('DESCRIPTION:$desc');
        buffer.writeln('STATUS:CONFIRMED');
        buffer.writeln('END:VEVENT');
      }
    }

    buffer.writeln('END:VCALENDAR');
    return buffer.toString();
  }

  /// Generates a print-ready, responsive HTML document with TAR UMT branding
  static String generateHtmlContent({
    required int week,
    required List<WeekDaySchedule> schedule,
    required AppUser user,
  }) {
    final weekRange = getWeekDateRange(week);
    final nowFormatted = DateFormat('d MMM yyyy, h:mm a').format(DateTime.now());

    int totalSessions = 0;
    int replacementSessions = 0;
    int replacedCount = 0;

    for (final d in schedule) {
      for (final s in d.slots) {
        if (s.isReplacement) replacementSessions++;
        if (s.isOriginalReplaced) replacedCount++;
        if (!s.isOriginalReplaced) totalSessions++;
      }
    }

    final buffer = StringBuffer();
    buffer.writeln('<!DOCTYPE html>');
    buffer.writeln('<html lang="en">');
    buffer.writeln('<head>');
    buffer.writeln('  <meta charset="UTF-8">');
    buffer.writeln('  <meta name="viewport" content="width=device-width, initial-scale=1.0">');
    buffer.writeln('  <title>TAR UMT Timetable - Week $week ($weekRange)</title>');
    buffer.writeln('  <style>');
    buffer.writeln('''
      :root {
        --primary: #0F1F3D;
        --secondary: #B91C1C;
        --accent: #D97706;
        --bg: #F8F5EF;
        --card-bg: #FFFFFF;
        --text-dark: #0F1F3D;
        --text-muted: #64748B;
        --border: #D4C9B4;
        --success: #166534;
        --purple: #6B21A8;
        --blue: #1E40AF;
      }
      * { box-sizing: border-box; margin: 0; padding: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif; }
      body { background-color: var(--bg); color: var(--text-dark); padding: 32px 20px; line-height: 1.5; }
      .container { max-width: 980px; margin: 0 auto; background: var(--card-bg); border-radius: 16px; border: 1px solid var(--border); box-shadow: 0 4px 20px rgba(0,0,0,0.06); overflow: hidden; }
      .header { background: linear-gradient(135deg, #0F1F3D 0%, #1E3A8A 100%); color: #F5F0E8; padding: 28px 32px; display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 16px; }
      .header-title h1 { font-size: 22px; font-weight: 800; letter-spacing: -0.5px; margin-bottom: 4px; }
      .header-title p { font-size: 13px; opacity: 0.85; font-family: monospace; }
      .print-btn { background: #B91C1C; color: #FFFFFF; border: none; padding: 10px 18px; border-radius: 8px; font-weight: 700; font-size: 13px; cursor: pointer; display: inline-flex; align-items: center; gap: 8px; box-shadow: 0 2px 6px rgba(0,0,0,0.2); }
      .print-btn:hover { background: #991B1B; }
      .user-meta { background: #F4EFE6; padding: 18px 32px; display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 14px; border-bottom: 1px solid var(--border); }
      .meta-item .label { font-size: 11px; font-weight: 700; color: var(--text-muted); text-transform: uppercase; letter-spacing: 0.5px; margin-bottom: 2px; }
      .meta-item .value { font-size: 14px; font-weight: 700; color: var(--text-dark); }
      .alert-banner { margin: 24px 32px 0 32px; padding: 14px 18px; border-radius: 10px; font-size: 13px; display: flex; align-items: center; gap: 12px; }
      .alert-replacement { background: #FEF3C7; border: 1px solid #FDE68A; color: #92400E; }
      .alert-replacement strong { font-weight: 700; }
      .stats-bar { display: flex; gap: 12px; padding: 20px 32px; flex-wrap: wrap; }
      .stat-badge { background: #EDE6D6; padding: 6px 14px; border-radius: 20px; font-size: 12px; font-weight: 700; color: var(--text-dark); }
      .day-card { margin: 0 32px 24px 32px; border: 1px solid var(--border); border-radius: 12px; overflow: hidden; }
      .day-header { background: #0F1F3D; color: #F5F0E8; padding: 10px 20px; display: flex; justify-content: space-between; align-items: center; }
      .day-header h3 { font-size: 15px; font-weight: 700; }
      .day-header span { font-size: 12px; opacity: 0.8; font-family: monospace; }
      table { width: 100%; border-collapse: collapse; font-size: 13px; }
      th { background: #F8F5EF; color: var(--text-muted); font-weight: 700; text-align: left; padding: 10px 16px; border-bottom: 1px solid var(--border); font-size: 11px; text-transform: uppercase; letter-spacing: 0.5px; }
      td { padding: 12px 16px; border-bottom: 1px solid #F0EBE1; vertical-align: middle; }
      tr:last-child td { border-bottom: none; }
      tr.replaced-row { background-color: #FEF2F2; opacity: 0.75; text-decoration: line-through; }
      tr.replacement-row { background-color: #FFFBEB; border-left: 4px solid var(--accent); }
      .badge { display: inline-block; padding: 3px 8px; border-radius: 4px; font-size: 11px; font-weight: 700; color: white; text-transform: uppercase; }
      .badge-lecture { background: var(--purple); }
      .badge-practical { background: var(--success); }
      .badge-tutorial { background: var(--blue); }
      .badge-replacement { background: var(--accent); }
      .status-pill { display: inline-block; padding: 2px 8px; border-radius: 12px; font-size: 10px; font-weight: 700; }
      .status-active { background: #DCFCE7; color: #166534; }
      .status-rep { background: #FEF3C7; color: #92400E; }
      .status-cancelled { background: #FEE2E2; color: #991B1B; }
      .empty-day { padding: 18px; text-align: center; color: var(--text-muted); font-style: italic; font-size: 13px; }
      .footer { background: #F8F5EF; padding: 18px 32px; border-top: 1px solid var(--border); display: flex; justify-content: space-between; align-items: center; font-size: 11px; color: var(--text-muted); flex-wrap: wrap; gap: 8px; }
      @media print {
        body { padding: 0; background: white; }
        .container { box-shadow: none; border: none; }
        .print-btn { display: none; }
        .day-card { break-inside: avoid; }
      }
    ''');
    buffer.writeln('  </style>');
    buffer.writeln('</head>');
    buffer.writeln('<body>');
    buffer.writeln('  <div class="container">');

    // Header
    buffer.writeln('    <div class="header">');
    buffer.writeln('      <div class="header-title">');
    buffer.writeln('        <h1>TAR UMT Academic Timetable</h1>');
    buffer.writeln('        <p>Short Semester 2026 · Week $week ($weekRange)</p>');
    buffer.writeln('      </div>');
    buffer.writeln('      <button class="print-btn" onclick="window.print()">🖨️ Print / Save as PDF</button>');
    buffer.writeln('    </div>');

    // User metadata
    buffer.writeln('    <div class="user-meta">');
    buffer.writeln('      <div class="meta-item"><div class="label">Name</div><div class="value">${user.name}</div></div>');
    buffer.writeln('      <div class="meta-item"><div class="label">User ID</div><div class="value">${user.id} (${user.isStudent ? "Student" : "Staff"})</div></div>');
    buffer.writeln('      <div class="meta-item"><div class="label">Faculty</div><div class="value">${user.faculty}</div></div>');
    buffer.writeln('      <div class="meta-item"><div class="label">Exported On</div><div class="value">$nowFormatted</div></div>');
    buffer.writeln('    </div>');

    // Replacement alert banner if active
    if (replacementSessions > 0 || replacedCount > 0) {
      buffer.writeln('    <div class="alert-banner alert-replacement">');
      buffer.writeln('      <span>⚠️</span>');
      buffer.writeln('      <div>');
      buffer.writeln('        <strong>Schedule Alert for Week $week:</strong> ');
      if (replacementSessions > 0) {
        buffer.writeln('This schedule includes <strong>$replacementSessions scheduled replacement class session(s)</strong>. ');
      }
      if (replacedCount > 0) {
        buffer.writeln('<strong>$replacedCount regular session(s)</strong> has been rescheduled/moved. ');
      }
      buffer.writeln('      </div>');
      buffer.writeln('    </div>');
    }

    // Stats bar
    buffer.writeln('    <div class="stats-bar">');
    buffer.writeln('      <div class="stat-badge">📅 Week $week of $kTotalSemesterWeeks</div>');
    buffer.writeln('      <div class="stat-badge">📚 $totalSessions Active Classes</div>');
    if (replacementSessions > 0) {
      buffer.writeln('      <div class="stat-badge" style="background:#FEF3C7; color:#92400E;">⭐ $replacementSessions Replacement Class${replacementSessions > 1 ? "es" : ""}</div>');
    }
    buffer.writeln('    </div>');

    // Days Schedule
    for (final daySchedule in schedule) {
      buffer.writeln('    <div class="day-card">');
      buffer.writeln('      <div class="day-header">');
      buffer.writeln('        <h3>${daySchedule.day}</h3>');
      buffer.writeln('        <span>${daySchedule.dateStr}</span>');
      buffer.writeln('      </div>');

      if (daySchedule.slots.isEmpty) {
        buffer.writeln('      <div class="empty-day">No classes scheduled on this day</div>');
      } else {
        buffer.writeln('      <table>');
        buffer.writeln('        <thead>');
        buffer.writeln('          <tr>');
        buffer.writeln('            <th style="width: 140px;">Time</th>');
        buffer.writeln('            <th>Course & Subject</th>');
        buffer.writeln('            <th style="width: 100px;">Type</th>');
        buffer.writeln('            <th style="width: 110px;">Venue</th>');
        buffer.writeln('            <th style="width: 150px;">Lecturer / Group</th>');
        buffer.writeln('            <th style="width: 150px;">Status</th>');
        buffer.writeln('          </tr>');
        buffer.writeln('        </thead>');
        buffer.writeln('        <tbody>');

        for (final slot in daySchedule.slots) {
          final rowClass = slot.isReplacement
              ? ' class="replacement-row"'
              : (slot.isOriginalReplaced ? ' class="replaced-row"' : '');

          String typeClass = 'badge-lecture';
          if (slot.type.toLowerCase().contains('practical') || slot.type.toLowerCase().contains('lab')) {
            typeClass = 'badge-practical';
          } else if (slot.type.toLowerCase().contains('tutorial')) {
            typeClass = 'badge-tutorial';
          } else if (slot.isReplacement) {
            typeClass = 'badge-replacement';
          }

          buffer.writeln('          <tr$rowClass>');
          buffer.writeln('            <td><strong>${formatClassTimeRange(slot.time)}</strong></td>');
          buffer.writeln('            <td>');
          if (slot.isReplacement) {
            buffer.writeln('              <div style="font-weight:700; color:#D97706;">⭐ ${slot.subject}</div>');
            if (slot.replacementNote != null) {
              buffer.writeln('              <div style="font-size:11px; color:#92400E; margin-top:2px;">${slot.replacementNote}</div>');
            }
          } else if (slot.isOriginalReplaced) {
            buffer.writeln('              <div style="font-weight:600; color:#94A3B8;">${slot.subject}</div>');
            if (slot.replacementNote != null) {
              buffer.writeln('              <div style="font-size:11px; color:#B91C1C; text-decoration:none; margin-top:2px;">${slot.replacementNote}</div>');
            }
          } else {
            buffer.writeln('              <div style="font-weight:700;">${slot.subject}</div>');
          }
          buffer.writeln('            </td>');
          buffer.writeln('            <td><span class="badge $typeClass">${slot.type}</span></td>');
          buffer.writeln('            <td><strong>📍 ${slot.room}</strong></td>');
          buffer.writeln('            <td>${slot.lecturer}${slot.classGroup != null ? " (${slot.classGroup})" : ""}</td>');
          buffer.writeln('            <td>');
          if (slot.isReplacement) {
            buffer.writeln('              <span class="status-pill status-rep">Replacement Class</span>');
          } else if (slot.isOriginalReplaced) {
            buffer.writeln('              <span class="status-pill status-cancelled">Replaced</span>');
          } else {
            buffer.writeln('              <span class="status-pill status-active">Active</span>');
          }
          buffer.writeln('            </td>');
          buffer.writeln('          </tr>');
        }

        buffer.writeln('        </tbody>');
        buffer.writeln('      </table>');
      }
      buffer.writeln('    </div>');
    }

    // Footer
    buffer.writeln('    <div class="footer">');
    buffer.writeln('      <span>Tunku Abdul Rahman University of Management and Technology (TAR UMT)</span>');
    buffer.writeln('      <span>Automated Timetable Export · Includes Active Replacement Sessions</span>');
    buffer.writeln('    </div>');

    buffer.writeln('  </div>');
    buffer.writeln('</body>');
    buffer.writeln('</html>');

    return buffer.toString();
  }

  /// Generates clean CSV spreadsheet content
  static String generateCsvContent({
    required int week,
    required List<WeekDaySchedule> schedule,
    required AppUser user,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('Week,Day,Date,Time,Subject,Type,Venue,Lecturer,Class Group,Is Replacement,Status,Notes');

    for (final daySchedule in schedule) {
      for (final slot in daySchedule.slots) {
        final isRepStr = slot.isReplacement ? 'YES' : 'NO';
        String status = 'Active';
        if (slot.isReplacement) status = 'Replacement Class (${slot.replacementStatus ?? "Approved"})';
        if (slot.isOriginalReplaced) status = 'Replaced/Rescheduled';

        final notes = (slot.replacementNote ?? '').replaceAll('"', '""');
        final subject = slot.subject.replaceAll('"', '""');
        final lecturer = slot.lecturer.replaceAll('"', '""');
        final room = slot.room.replaceAll('"', '""');
        final group = (slot.classGroup ?? '').replaceAll('"', '""');

        buffer.writeln(
          '$week,"${daySchedule.day}","${daySchedule.dateStr}","${slot.time}","$subject","${slot.type}","$room","$lecturer","$group","$isRepStr","$status","$notes"',
        );
      }
    }

    return buffer.toString();
  }

  /// Generates an official, standards-compliant PDF 1.4 timetable document in pure Dart.
  /// Features:
  /// - Official TAR UMT logo header (JPEG Image XObject)
  /// - Landscape A4 dimensions (841.89 x 595.28 pt)
  /// - First column: Days (Monday to Sunday, Mon - Sun)
  /// - First row: Time slots from 8AM - 8.30AM to 9.30PM - 10.00PM (28 half-hour slots)
  /// - Class sessions span across their exact time slots with color-coded badges
  /// - Approved replacement class adjustments highlighted with amber badges
  static Uint8List generatePdfBytes({
    required int week,
    required List<WeekDaySchedule> schedule,
    required AppUser user,
    Uint8List? logoBytes,
  }) {
    final Uint8List finalLogoBytes =
        (logoBytes != null && logoBytes.isNotEmpty) ? logoBytes : getTarumtLogoBytes();

    final nowFormatted = DateFormat('d MMM yyyy, h:mm a').format(DateTime.now());
    final weekRange = getWeekDateRange(week);

    int totalSessions = 0;
    int replacementSessions = 0;
    for (final d in schedule) {
      for (final s in d.slots) {
        if (!s.isOriginalReplaced) totalSessions++;
        if (s.isReplacement) replacementSessions++;
      }
    }

    final streamBuf = StringBuffer();

    // Helper to sanitize ASCII for WinAnsiEncoding
    String esc(String s) {
      return s
          .replaceAll(r'\', r'\\')
          .replaceAll('(', r'\(')
          .replaceAll(')', r'\)')
          .replaceAll(RegExp(r'[^\x20-\x7E]'), ' ');
    }

    String fmtTime(int m) {
      final h = m ~/ 60;
      final min = m % 60;
      final ampm = h < 12 ? 'AM' : 'PM';
      int h12 = h <= 12 ? h : h - 12;
      if (h12 == 0) h12 = 12;
      return min == 0 ? '$h12$ampm' : '$h12.${min.toString().padLeft(2, '0')}$ampm';
    }

    // Landscape A4 dimensions: 841.89 x 595.28
    // 0. Base canvas background
    streamBuf.writeln('q');
    streamBuf.writeln('1 1 1 rg');
    streamBuf.writeln('0 0 841.89 595.28 re f');
    streamBuf.writeln('Q');

    // 1. Header: TAR UMT Logo (Always render official graphic logo)
    const double logoX = 20.4;
    const double logoY = 541.5;
    const double logoW = 125.0;
    const double logoH = 36.5;

    streamBuf.writeln('q');
    streamBuf.writeln('$logoW 0 0 $logoH $logoX $logoY cm');
    streamBuf.writeln('/Im1 Do');
    streamBuf.writeln('Q');

    // 2. Header Text (Title & Subtitle)
    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 10.5 Tf');
    streamBuf.writeln('0.059 0.122 0.239 rg'); // Navy #0F1F3D
    streamBuf.writeln('155 566 Td');
    streamBuf.writeln('(${esc("TUNKU ABDUL RAHMAN UNIVERSITY OF MANAGEMENT AND TECHNOLOGY")}) Tj');
    streamBuf.writeln('ET');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 9.5 Tf');
    streamBuf.writeln('0.725 0.110 0.110 rg'); // Red #B91C1C
    streamBuf.writeln('155 553 Td');
    streamBuf.writeln('(${esc("OFFICIAL ACADEMIC TIMETABLE - SHORT SEMESTER 2026 - WEEK $week")}) Tj');
    streamBuf.writeln('ET');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F1 7.5 Tf');
    streamBuf.writeln('0.392 0.455 0.545 rg'); // Slate #64748B
    streamBuf.writeln('155 542 Td');
    streamBuf.writeln('(${esc("Date: $weekRange  |  Exported: $nowFormatted")}) Tj');
    streamBuf.writeln('ET');

    // 3. User Metadata Box (top right)
    streamBuf.writeln('q');
    streamBuf.writeln('0.972 0.961 0.937 rg'); // #F8F5EF
    streamBuf.writeln('0.831 0.788 0.706 RG'); // #D4C9B4
    streamBuf.writeln('0.75 w');
    streamBuf.writeln('560 538 261.4 42 re B');
    streamBuf.writeln('Q');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 7.5 Tf');
    streamBuf.writeln('0.059 0.122 0.239 rg');
    streamBuf.writeln('570 567 Td');
    streamBuf.writeln('(${esc("User: ")}) Tj');
    streamBuf.writeln('/F1 7.5 Tf');
    streamBuf.writeln('(${esc("${user.name} (${user.id})")}) Tj');
    streamBuf.writeln('ET');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 7.5 Tf');
    streamBuf.writeln('0.059 0.122 0.239 rg');
    streamBuf.writeln('570 555 Td');
    streamBuf.writeln('(${esc("Faculty: ")}) Tj');
    streamBuf.writeln('/F1 7.5 Tf');
    streamBuf.writeln('(${esc(user.faculty)}) Tj');
    streamBuf.writeln('ET');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 7.5 Tf');
    streamBuf.writeln('0.059 0.122 0.239 rg');
    streamBuf.writeln('570 543 Td');
    streamBuf.writeln('(${esc("Role / Status: ")}) Tj');
    streamBuf.writeln('/F2 7.5 Tf');
    streamBuf.writeln('0.086 0.396 0.204 rg');
    streamBuf.writeln('(${esc("${user.isStaff ? "Academic Teaching Staff" : "Student"} - Active Timetable")}) Tj');
    streamBuf.writeln('ET');

    // 4. Alert / Replacement Status Bar
    if (replacementSessions > 0) {
      streamBuf.writeln('q');
      streamBuf.writeln('0.996 0.925 0.925 rg'); // Soft Red #FEE2E2
      streamBuf.writeln('0.863 0.149 0.149 RG'); // Red #DC2626
      streamBuf.writeln('0.75 w');
      streamBuf.writeln('20.4 517 801.0 16 re B');
      streamBuf.writeln('Q');

      streamBuf.writeln('BT');
      streamBuf.writeln('/F2 7 Tf');
      streamBuf.writeln('0.600 0.080 0.080 rg'); // Dark Red #991B1B
      streamBuf.writeln('28 522 Td');
      streamBuf.writeln('(${esc("[!] REPLACEMENT CLASS ADJUSTMENT: Week $week includes $replacementSessions approved replacement class session(s) adjusted on the timetable.")}) Tj');
      streamBuf.writeln('ET');
    } else {
      streamBuf.writeln('q');
      streamBuf.writeln('0.941 0.992 0.957 rg'); // Light Green #F0FDF4
      streamBuf.writeln('0.733 0.969 0.816 RG'); // #BBF7D0
      streamBuf.writeln('0.75 w');
      streamBuf.writeln('20.4 517 801.0 16 re B');
      streamBuf.writeln('Q');

      streamBuf.writeln('BT');
      streamBuf.writeln('/F2 7 Tf');
      streamBuf.writeln('0.086 0.396 0.204 rg'); // #166534
      streamBuf.writeln('28 522 Td');
      streamBuf.writeln('(${esc("All classes scheduled this week are regular semester sessions. Total sessions: $totalSessions")}) Tj');
      streamBuf.writeln('ET');
    }

    // Legend on the right of banner
    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 6 Tf');
    streamBuf.writeln('0.345 0.110 0.529 rg'); // Purple
    streamBuf.writeln('545 522 Td');
    streamBuf.writeln('(${esc("Lecture")}) Tj');
    streamBuf.writeln('ET');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 6 Tf');
    streamBuf.writeln('0.078 0.325 0.176 rg'); // Green
    streamBuf.writeln('605 522 Td');
    streamBuf.writeln('(${esc("Practical")}) Tj');
    streamBuf.writeln('ET');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 6 Tf');
    streamBuf.writeln('0.118 0.227 0.541 rg'); // Blue
    streamBuf.writeln('665 522 Td');
    streamBuf.writeln('(${esc("Tutorial")}) Tj');
    streamBuf.writeln('ET');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 6 Tf');
    streamBuf.writeln('0.750 0.100 0.100 rg'); // Red #B91C1C
    streamBuf.writeln('725 522 Td');
    streamBuf.writeln('(${esc("Replacement")}) Tj');
    streamBuf.writeln('ET');

    // 5. Table Header: First row is Time (8AM - 8.30AM, 8.30AM-9AM, ... 9.30PM - 10.00PM)
    const double tableLeft = 20.4;
    const double dayColWidth = 52.0;
    const double colWidth = 26.75;
    const int totalSlots = 28; // 8:00 AM to 10:00 PM (14 hours * 2 = 28 slots)
    const double headerHeight = 24.0;
    const double tableHeaderY = 490.0;

    // Header Background
    streamBuf.writeln('q');
    streamBuf.writeln('0.059 0.122 0.239 rg'); // Navy #0F1F3D
    streamBuf.writeln('$tableLeft $tableHeaderY 801.0 $headerHeight re f');
    streamBuf.writeln('Q');

    // Day Header Label
    streamBuf.writeln('BT');
    streamBuf.writeln('/F2 6.5 Tf');
    streamBuf.writeln('1 1 1 rg');
    streamBuf.writeln('${tableLeft + 6.5} ${tableHeaderY + 10} Td');
    streamBuf.writeln('(${esc("DAY / TIME")}) Tj');
    streamBuf.writeln('ET');

    // 28 Time Slot Header Columns
    for (int i = 0; i < totalSlots; i++) {
      final int s = 480 + i * 30;
      final int e = s + 30;
      final double colX = tableLeft + dayColWidth + i * colWidth;

      // Vertical line separator
      streamBuf.writeln('q');
      streamBuf.writeln('0.200 0.250 0.350 RG');
      streamBuf.writeln('0.5 w');
      streamBuf.writeln('$colX $tableHeaderY m');
      streamBuf.writeln('$colX ${tableHeaderY + headerHeight} l');
      streamBuf.writeln('S');
      streamBuf.writeln('Q');

      final String l1 = '${fmtTime(s)} -';
      final String l2 = (i == totalSlots - 1) ? '10.00PM' : fmtTime(e);

      final double w1 = l1.length * 4.8 * 0.52;
      final double w2 = l2.length * 4.8 * 0.52;
      final double x1 = colX + (colWidth - w1) / 2;
      final double x2 = colX + (colWidth - w2) / 2;

      streamBuf.writeln('BT');
      streamBuf.writeln('/F2 4.8 Tf');
      streamBuf.writeln('0.961 0.941 0.910 rg');
      streamBuf.writeln('${x1.toStringAsFixed(2)} ${tableHeaderY + 13} Td');
      streamBuf.writeln('(${esc(l1)}) Tj');
      streamBuf.writeln('ET');

      streamBuf.writeln('BT');
      streamBuf.writeln('/F2 4.8 Tf');
      streamBuf.writeln('0.961 0.941 0.910 rg');
      streamBuf.writeln('${x2.toStringAsFixed(2)} ${tableHeaderY + 4} Td');
      streamBuf.writeln('(${esc(l2)}) Tj');
      streamBuf.writeln('ET');
    }

    // 6. Days Rows (Monday - Sunday)
    const List<String> dayNames = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];

    const double rowHeight = 62.0;

    for (int d = 0; d < dayNames.length; d++) {
      final String day = dayNames[d];
      final double rowTop = tableHeaderY - d * rowHeight;
      final double rowBot = rowTop - rowHeight;

      // Find schedule for this day
      WeekDaySchedule? daySchedule;
      for (final s in schedule) {
        if (s.day.trim().toLowerCase() == day.trim().toLowerCase()) {
          daySchedule = s;
          break;
        }
      }

      final String dateStr = daySchedule?.dateStr ?? '';
      final List<WeekScheduleSlot> activeSlots = (daySchedule?.slots ?? [])
          .where((s) => !s.isOriginalReplaced)
          .toList();

      // 6.1 First Column: Days (Mon - Sun)
      streamBuf.writeln('q');
      streamBuf.writeln('0.972 0.961 0.937 rg'); // Light warm cream #F8F5EF
      streamBuf.writeln('0.831 0.788 0.706 RG'); // Border #D4C9B4
      streamBuf.writeln('0.75 w');
      streamBuf.writeln('$tableLeft ${rowBot.toStringAsFixed(2)} $dayColWidth ${rowHeight.toStringAsFixed(2)} re B');
      streamBuf.writeln('Q');

      // Day Title (e.g. MON)
      streamBuf.writeln('BT');
      streamBuf.writeln('/F2 9 Tf');
      streamBuf.writeln('0.059 0.122 0.239 rg'); // Navy #0F1F3D
      streamBuf.writeln('${tableLeft + 6} ${(rowTop - 25).toStringAsFixed(2)} Td');
      streamBuf.writeln('(${esc(day.substring(0, 3).toUpperCase())}) Tj');
      streamBuf.writeln('ET');

      // Date string (e.g. 09/11/2026)
      streamBuf.writeln('BT');
      streamBuf.writeln('/F1 7 Tf');
      streamBuf.writeln('0.392 0.455 0.545 rg'); // Slate #64748B
      streamBuf.writeln('${tableLeft + 6} ${(rowTop - 38).toStringAsFixed(2)} Td');
      streamBuf.writeln('(${esc(dateStr)}) Tj');
      streamBuf.writeln('ET');

      // 6.2 Empty Grid Cells (Columns 0 to 27)
      for (int c = 0; c < totalSlots; c++) {
        final double cellX = tableLeft + dayColWidth + c * colWidth;
        final String fill = (c % 2 == 1) ? '0.985 0.980 0.972 rg' : '1 1 1 rg';
        streamBuf.writeln('q');
        streamBuf.writeln(fill);
        streamBuf.writeln('0.898 0.871 0.788 RG'); // Border #E5DEC9
        streamBuf.writeln('0.4 w');
        streamBuf.writeln('${cellX.toStringAsFixed(2)} ${rowBot.toStringAsFixed(2)} ${colWidth.toStringAsFixed(2)} ${rowHeight.toStringAsFixed(2)} re B');
        streamBuf.writeln('Q');
      }

      // 6.3 Class Session Cards (rendered spanning their exact start and end columns)
      for (final slot in activeSlots) {
        final int startMin = getStartMinutes(slot.time);
        final int endMin = getEndMinutes(slot.time, startMin);

        final int sCol = ((startMin - 480) / 30).floor().clamp(0, totalSlots - 1);
        final int eCol = ((endMin - 480 + 29) / 30).floor().clamp(sCol + 1, totalSlots);
        final int span = eCol - sCol;

        final double cardX = tableLeft + dayColWidth + sCol * colWidth + 1.2;
        final double cardW = span * colWidth - 2.4;
        final double cardY = rowBot + 2.0;
        final double cardH = rowHeight - 4.0;

        String fillRgb = '0.953 0.910 1.000 rg'; // Purple Lecture
        String strokeRgb = '0.659 0.333 0.969 RG';
        String titleRgb = '0.345 0.110 0.529 rg';

        if (slot.isReplacement) {
          fillRgb = '0.996 0.886 0.886 rg'; // Red Replacement Fill #FEE2E2
          strokeRgb = '0.863 0.149 0.149 RG'; // Red Border #DC2626
          titleRgb = '0.600 0.080 0.080 rg'; // Dark Red Course Code #991B1B
        } else if (slot.type.toLowerCase().contains('practical') || slot.type.toLowerCase().contains('lab')) {
          fillRgb = '0.863 0.988 0.906 rg'; // Green #DCFCE7
          strokeRgb = '0.133 0.773 0.369 RG'; // #22C55E
          titleRgb = '0.078 0.325 0.176 rg'; // #14532D
        } else if (slot.type.toLowerCase().contains('tutorial')) {
          fillRgb = '0.859 0.918 0.996 rg'; // Blue #DBEAFE
          strokeRgb = '0.231 0.510 0.965 RG'; // #3B82F6
          titleRgb = '0.118 0.227 0.541 rg'; // #1E3A8A
        }

        // Draw Card Box
        streamBuf.writeln('q');
        streamBuf.writeln(fillRgb);
        streamBuf.writeln(strokeRgb);
        streamBuf.writeln('0.8 w');
        streamBuf.writeln('${cardX.toStringAsFixed(2)} ${cardY.toStringAsFixed(2)} ${cardW.toStringAsFixed(2)} ${cardH.toStringAsFixed(2)} re B');
        streamBuf.writeln('Q');

        final String courseCodeDisplay = extractCourseCodeWithType(slot.subject, slot.type);
        final String venueDisplay = slot.room.isNotEmpty ? slot.room : 'TBA';
        final String staffDisplay = slot.lecturer.isNotEmpty ? slot.lecturer : 'Academic Staff';
        final String timeDisplay = formatClassTimeRange(slot.time);

        final double maxContentW = cardW - 3.0;
        final bool isNarrow = cardW < 60.0;

        final double fsCourse = isNarrow ? 6.8 : 7.5;
        final double fsVenue = isNarrow ? 6.2 : 7.0;
        final double fsStaff = isNarrow ? 5.8 : 6.5;
        final double fsTime = isNarrow ? 5.8 : 6.5;

        // Wrap each of the 4 essential fields onto next line if too long for grid cell
        final courseLines = wrapFieldToLines(courseCodeDisplay, maxContentW, fsCourse, true);
        final venueLines = wrapFieldToLines(venueDisplay, maxContentW, fsVenue, true);
        final staffLines = wrapFieldToLines(staffDisplay, maxContentW, fsStaff, false);
        final timeLines = wrapFieldToLines(timeDisplay, maxContentW, fsTime, true);

        // Build list of all lines to render in the center of the grid cell
        final List<Map<String, dynamic>> linesToDraw = [];

        for (final l in courseLines) {
          linesToDraw.add({
            'text': l,
            'fontSize': fsCourse,
            'isBold': true,
            'color': titleRgb,
          });
        }
        for (final l in venueLines) {
          linesToDraw.add({
            'text': l,
            'fontSize': fsVenue,
            'isBold': true,
            'color': slot.isReplacement ? '0.500 0.060 0.060 rg' : '0.059 0.122 0.239 rg', // Navy / Deep Red
          });
        }
        for (final l in staffLines) {
          linesToDraw.add({
            'text': l,
            'fontSize': fsStaff,
            'isBold': false,
            'color': slot.isReplacement ? '0.450 0.080 0.080 rg' : '0.200 0.250 0.333 rg', // Slate / Red Slate
          });
        }
        for (final l in timeLines) {
          linesToDraw.add({
            'text': l,
            'fontSize': fsTime,
            'isBold': true,
            'color': slot.isReplacement ? '0.550 0.070 0.070 rg' : '0.300 0.350 0.420 rg', // Slate / Deep Red
          });
        }

        final int totalL = linesToDraw.length;
        double lineSpacing = 11.5;
        if (totalL == 5) {
          lineSpacing = 9.8;
        } else if (totalL == 6) {
          lineSpacing = 8.5;
        } else if (totalL >= 7) {
          lineSpacing = (cardH - 10.0) / (totalL - 1);
        }

        // Center vertically in the grid cell
        final double cardCenterY = cardY + cardH / 2.0;
        final double totalBlockH = (totalL - 1) * lineSpacing;
        final double startBaselineY = cardCenterY - 2.2 + totalBlockH / 2.0;

        for (int lineIdx = 0; lineIdx < totalL; lineIdx++) {
          final item = linesToDraw[lineIdx];
          final String lineText = item['text'] as String;
          final double fs = item['fontSize'] as double;
          final bool bold = item['isBold'] as bool;
          final String color = item['color'] as String;

          final double textW = measureTextWidth(lineText, fs, bold);
          // Center horizontally in the grid cell
          double lineX = cardX + (cardW - textW) / 2.0;
          if (lineX < cardX + 1.5) lineX = cardX + 1.5;

          final double lineY = startBaselineY - lineIdx * lineSpacing;

          streamBuf.writeln('BT');
          streamBuf.writeln('${bold ? "/F2" : "/F1"} ${fs.toStringAsFixed(1)} Tf');
          streamBuf.writeln(color);
          streamBuf.writeln('${lineX.toStringAsFixed(2)} ${lineY.toStringAsFixed(2)} Td');
          streamBuf.writeln('(${esc(lineText)}) Tj');
          streamBuf.writeln('ET');
        }
      }
    }

    // 7. Footer
    streamBuf.writeln('q');
    streamBuf.writeln('0.831 0.788 0.706 RG'); // Border #D4C9B4
    streamBuf.writeln('0.5 w');
    streamBuf.writeln('$tableLeft 46 801.0 0.5 re S');
    streamBuf.writeln('Q');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F1 7 Tf');
    streamBuf.writeln('0.392 0.455 0.545 rg');
    streamBuf.writeln('$tableLeft 32 Td');
    streamBuf.writeln('(${esc("TUNKU ABDUL RAHMAN UNIVERSITY OF MANAGEMENT AND TECHNOLOGY (TAR UMT) - OFFICIAL TIMETABLE")}) Tj');
    streamBuf.writeln('ET');

    streamBuf.writeln('BT');
    streamBuf.writeln('/F1 7 Tf');
    streamBuf.writeln('0.392 0.455 0.545 rg');
    streamBuf.writeln('580 32 Td');
    streamBuf.writeln('(${esc("Short Semester 2026 - Week $week of $kTotalSemesterWeeks - Generated by TAR UMT Portal")}) Tj');
    streamBuf.writeln('ET');

    final streamBytes = utf8.encode(streamBuf.toString());

    // Assemble PDF 1.4 document structure
    final docBuffer = BytesBuilder();
    docBuffer.add(utf8.encode('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n'));

    final offsets = <int>[];

    void writeObj(String body) {
      offsets.add(docBuffer.length);
      final s = '${offsets.length} 0 obj\n$body\nendobj\n';
      docBuffer.add(utf8.encode(s));
    }

    // Obj 1: Catalog
    writeObj('<< /Type /Catalog /Pages 2 0 R /ViewerPreferences << /DisplayDocTitle true >> >>');

    // Obj 2: Pages
    writeObj('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');

    // Obj 3: Page (Landscape A4: 841.89 x 595.28)
    writeObj(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 841.89 595.28] /Contents 4 0 R '
      '/Resources << /Font << /F1 5 0 R /F2 6 0 R >> /XObject << /Im1 7 0 R >> >> >>',
    );

    // Obj 4: Content Stream
    final streamHeader = '<< /Length ${streamBytes.length} >>\nstream\n';
    final streamFooter = '\nendstream';
    offsets.add(docBuffer.length);
    final objHeader = '${offsets.length} 0 obj\n$streamHeader';
    docBuffer.add(utf8.encode(objHeader));
    docBuffer.add(streamBytes);
    docBuffer.add(utf8.encode('$streamFooter\nendobj\n'));

    // Obj 5: Font F1 (Helvetica)
    writeObj('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');

    // Obj 6: Font F2 (Helvetica-Bold)
    writeObj('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');

    // Obj 7: Image XObject (TAR UMT Official Graphic Logo)
    offsets.add(docBuffer.length);
    final imgHeader =
        '${offsets.length} 0 obj\n'
        '<< /Type /XObject /Subtype /Image /Width 709 /Height 207 '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode '
        '/Length ${finalLogoBytes.length} >>\nstream\n';
    docBuffer.add(utf8.encode(imgHeader));
    docBuffer.add(finalLogoBytes);
    docBuffer.add(utf8.encode('\nendstream\nendobj\n'));

    // Obj 8: Document Information
    final String sanitizedId = user.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final String docTitle = 'Timetable_Week${week}_$sanitizedId';
    writeObj(
      '<< /Title (${esc(docTitle)}) /Author (${esc("TAR UMT")}) '
      '/Subject (${esc("Academic Timetable Week $week")}) /Creator (${esc("TAR UMT Portal")}) >>',
    );

    // Cross-Reference Table
    final xrefOffset = docBuffer.length;
    final xrefBuf = StringBuffer();
    xrefBuf.writeln('xref');
    xrefBuf.writeln('0 ${offsets.length + 1}');
    xrefBuf.writeln('0000000000 65535 f ');
    for (final off in offsets) {
      xrefBuf.writeln('${off.toString().padLeft(10, '0')} 00000 n ');
    }
    xrefBuf.writeln('trailer');
    xrefBuf.writeln('<< /Size ${offsets.length + 1} /Root 1 0 R /Info 8 0 R >>');
    xrefBuf.writeln('startxref');
    xrefBuf.writeln('$xrefOffset');
    xrefBuf.writeln('%%EOF');
    docBuffer.add(utf8.encode(xrefBuf.toString()));

    return docBuffer.toBytes();
  }

  /// Saves the exported timetable file reliably across Android, Windows, Web, and desktop
  static Future<ExportSaveResult> saveExportFile({
    required String fileName,
    String? content,
    Uint8List? byteData,
    required String mimeType,
    required String typeLabel,
    required String extension,
  }) async {
    final Uint8List dataBytes = byteData ?? Uint8List.fromList(utf8.encode(content ?? ''));

    // 1. Web environment: trigger immediate browser download with exact fileName
    if (kIsWeb) {
      await downloadPdfDocument(
        bytes: dataBytes,
        documentUrl: null,
        fileName: fileName,
        baseUrl: '',
      );
      return ExportSaveResult(
        success: true,
        savedPath: 'Browser Downloads / $fileName',
        fileName: fileName,
        content: content ?? '',
        byteData: dataBytes,
      );
    }

    // 2. Desktop (Windows / macOS / Linux) file_selector picker
    if (!Platform.isAndroid && !Platform.isIOS) {
      try {
        final location = await getSaveLocation(
          suggestedName: fileName,
          acceptedTypeGroups: [
            XTypeGroup(
              label: typeLabel,
              extensions: [extension],
              mimeTypes: [mimeType],
            ),
          ],
        );

        if (location != null) {
          final file = File(location.path);
          await file.writeAsBytes(dataBytes);
          return ExportSaveResult(
            success: true,
            savedPath: location.path,
            fileName: fileName,
            content: content ?? '',
            byteData: dataBytes,
          );
        }
      } catch (e) {
        debugPrint('Desktop file_selector getSaveLocation error: $e');
      }

      // Fallback directly to user's Downloads directory on Desktop
      try {
        String? dirPath;
        if (Platform.isWindows) {
          final userProfile = Platform.environment['USERPROFILE'];
          if (userProfile != null) {
            final dl = Directory('$userProfile\\Downloads');
            if (dl.existsSync()) {
              dirPath = dl.path;
            } else {
              final doc = Directory('$userProfile\\Documents');
              if (doc.existsSync()) dirPath = doc.path;
            }
          }
        } else {
          final home = Platform.environment['HOME'];
          if (home != null) {
            final dl = Directory('$home/Downloads');
            if (dl.existsSync()) dirPath = dl.path;
          }
        }

        if (dirPath != null) {
          final fullPath = '$dirPath${Platform.pathSeparator}$fileName';
          final file = File(fullPath);
          await file.writeAsBytes(dataBytes);
          return ExportSaveResult(
            success: true,
            savedPath: fullPath,
            fileName: fileName,
            content: content ?? '',
            byteData: dataBytes,
          );
        }
      } catch (e) {
        debugPrint('Desktop fallback save error: $e');
      }
    }

    // 3. Android & Mobile strategies
    try {
      // Strategy 0: Android Native MediaStore.Downloads (Android 10, 11, 12, 13, 14 compatible)
      if (Platform.isAndroid) {
        try {
          const fileChannel = MethodChannel('tarc.edu.my.tarumt_portal_1/file_utils');
          final savedPath = await fileChannel.invokeMethod<String>('saveToDownloads', {
            'fileName': fileName,
            'bytes': dataBytes,
            'mimeType': mimeType,
          });
          if (savedPath != null && savedPath.isNotEmpty) {
            return ExportSaveResult(
              success: true,
              savedPath: savedPath,
              fileName: fileName,
              content: content ?? '',
              byteData: dataBytes,
            );
          }
        } catch (e) {
          debugPrint('Android MediaStore saveToDownloads notice: $e');
        }
      }

      // Strategy A: Android Public Downloads folder (/storage/emulated/0/Download)
      if (Platform.isAndroid) {
        try {
          final dlDir = Directory('/storage/emulated/0/Download');
          if (dlDir.existsSync()) {
            final targetPath = '${dlDir.path}${Platform.pathSeparator}$fileName';
            final file = File(targetPath);
            await file.writeAsBytes(dataBytes);
            return ExportSaveResult(
              success: true,
              savedPath: targetPath,
              fileName: fileName,
              content: content ?? '',
              byteData: dataBytes,
            );
          }
        } catch (e) {
          debugPrint('Android public Download write error: $e');
        }
      }

      // Strategy B: path_provider getDownloadsDirectory
      try {
        final dlDir = await getDownloadsDirectory();
        if (dlDir != null && dlDir.existsSync()) {
          final targetPath = '${dlDir.path}${Platform.pathSeparator}$fileName';
          final file = File(targetPath);
          await file.writeAsBytes(dataBytes);
          return ExportSaveResult(
            success: true,
            savedPath: targetPath,
            fileName: fileName,
            content: content ?? '',
            byteData: dataBytes,
          );
        }
      } catch (e) {
        debugPrint('path_provider getDownloadsDirectory error: $e');
      }

      // Strategy C: path_provider getExternalStorageDirectory (Android external app directory)
      if (Platform.isAndroid) {
        try {
          final extDir = await getExternalStorageDirectory();
          if (extDir != null) {
            final targetPath = '${extDir.path}${Platform.pathSeparator}$fileName';
            final file = File(targetPath);
            await file.writeAsBytes(dataBytes);
            return ExportSaveResult(
              success: true,
              savedPath: targetPath,
              fileName: fileName,
              content: content ?? '',
              byteData: dataBytes,
            );
          }
        } catch (e) {
          debugPrint('path_provider getExternalStorageDirectory error: $e');
        }
      }

      // Strategy D: path_provider getApplicationDocumentsDirectory (always reliable fallback)
      final appDocDir = await getApplicationDocumentsDirectory();
      final targetPath = '${appDocDir.path}${Platform.pathSeparator}$fileName';
      final file = File(targetPath);
      await file.writeAsBytes(dataBytes);
      return ExportSaveResult(
        success: true,
        savedPath: targetPath,
        fileName: fileName,
        content: content ?? '',
        byteData: dataBytes,
      );
    } catch (e) {
      debugPrint('All save strategies failed: $e');
      return ExportSaveResult(
        success: false,
        errorMessage: e.toString(),
        fileName: fileName,
        content: content ?? '',
        byteData: dataBytes,
      );
    }
  }
}
