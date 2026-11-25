import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

const List<String> kWeekDays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// Current semester configuration: Short Semester (7 weeks)
/// Starting from Monday, 2 November 2026 (02/11/2026 - 20/12/2026)
const int kTotalSemesterWeeks = 7;
final DateTime kSemesterStartDate = DateTime(2026, 11, 2);

class SpecialWeekInfo {
  final String label;
  final Color color;
  final Color bg;

  const SpecialWeekInfo({
    required this.label,
    required this.color,
    required this.bg,
  });
}

/// Academic calendar milestones for the 7-week short semester
const Map<int, SpecialWeekInfo> kSpecialWeeks = {
  4: SpecialWeekInfo(
    label: 'Midterm Assessment',
    color: Color(0xFF92400E),
    bg: Color(0xFFFEF3C7),
  ),
  6: SpecialWeekInfo(
    label: 'Revision Week',
    color: Color(0xFF0E7490),
    bg: Color(0xFFE0F2FE),
  ),
  7: SpecialWeekInfo(
    label: 'Examination Week',
    color: Color(0xFF991B1B),
    bg: Color(0xFFFEE2E2),
  ),
};

class PublicHoliday {
  final DateTime date;
  final String name; // e.g. "Replacement Of Deepavali"
  final String description; // e.g. "Deepavali Public Holiday in lieu"
  final String dateDisplay; // e.g. "9/11/2026 (Mon)"

  const PublicHoliday({
    required this.date,
    required this.name,
    required this.description,
    required this.dateDisplay,
  });
}

/// Official Public Holidays during the 7-week short semester (02/11/2026 - 20/12/2026)
final List<PublicHoliday> kSemesterPublicHolidays = [
  PublicHoliday(
    date: DateTime(2026, 11, 8),
    name: 'Deepavali',
    description: 'National Public Holiday',
    dateDisplay: '8/11/2026 (Sun)',
  ),
  PublicHoliday(
    date: DateTime(2026, 11, 9),
    name: 'Replacement Of Deepavali',
    description: 'Deepavali Public Holiday in lieu',
    dateDisplay: '9/11/2026 (Mon)',
  ),
  PublicHoliday(
    date: DateTime(2026, 12, 11),
    name: "Sultan of Selangor's Birthday",
    description: 'State Public Holiday',
    dateDisplay: '11/12/2026 (Fri)',
  ),
];

PublicHoliday? getPublicHoliday(DateTime date) {
  for (final h in kSemesterPublicHolidays) {
    if (h.date.year == date.year && h.date.month == date.month && h.date.day == date.day) {
      return h;
    }
  }
  return null;
}

PublicHoliday? getPublicHolidayForDay(int week, String dayName) {
  final dayIndex = kWeekDays.indexOf(dayName);
  if (dayIndex == -1) return null;
  final targetDate = kSemesterStartDate.add(Duration(days: (week - 1) * 7 + dayIndex));
  return getPublicHoliday(targetDate);
}

List<PublicHoliday> getPublicHolidaysForWeek(int week) {
  final start = kSemesterStartDate.add(Duration(days: (week - 1) * 7));
  final end = start.add(const Duration(days: 6));
  final s = DateTime(start.year, start.month, start.day);
  final e = DateTime(end.year, end.month, end.day);
  return kSemesterPublicHolidays.where((h) {
    final d = DateTime(h.date.year, h.date.month, h.date.day);
    return !d.isBefore(s) && !d.isAfter(e);
  }).toList();
}

/// Computes the academic semester week (1 to 7) for a given DateTime.
/// If date is before semester start, returns 1.
/// If date is after semester end, caps at kTotalSemesterWeeks (7).
int getCurrentSemesterWeek([DateTime? date]) {
  final d = date ?? DateTime.now();
  final target = DateTime(d.year, d.month, d.day);
  final start = DateTime(kSemesterStartDate.year, kSemesterStartDate.month, kSemesterStartDate.day);
  final diffDays = target.difference(start).inDays;
  if (diffDays < 0) return 1;
  final week = (diffDays / 7).floor() + 1;
  if (week > kTotalSemesterWeeks) return kTotalSemesterWeeks;
  return week;
}

/// Returns the full name of the day ('Monday' .. 'Sunday') for a given DateTime.
String getCurrentDayName([DateTime? date]) {
  final d = date ?? DateTime.now();
  final idx = d.weekday - 1; // weekday 1=Monday, 7=Sunday
  if (idx >= 0 && idx < kWeekDays.length) {
    return kWeekDays[idx];
  }
  return 'Monday';
}

/// Returns the formatted date string (e.g. '7/11/2026') for a given week and day name.
String getSpecificDate(int week, String dayName) {
  final dayIndex = kWeekDays.indexOf(dayName);
  if (dayIndex == -1) return '';
  final targetDate = kSemesterStartDate.add(Duration(days: (week - 1) * 7 + dayIndex));
  return DateFormat('d/M/yyyy').format(targetDate);
}

/// Returns the date range string for a given week (e.g. '2/11/2026 - 8/11/2026').
String getWeekDateRange(int week) {
  final startDate = kSemesterStartDate.add(Duration(days: (week - 1) * 7));
  final endDate = startDate.add(const Duration(days: 6));
  return '${startDate.day}/${startDate.month}/${startDate.year} - ${endDate.day}/${endDate.month}/${endDate.year}';
}

/// Parses start and end minutes from a time slot string like '9AM-11AM', '6.30PM-8.30PM', '11:00-13:00'.
(int, int)? parseSlotStartAndEndMinutes(String timeStr) {
  try {
    final parts = timeStr.split(RegExp(r'[-–]'));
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
  } catch (_) {
    return null;
  }
}

/// Checks whether a timetable slot in a given semester week, day, and time has already passed.
/// If slot date is before today, returns true.
/// If slot date is today, returns true if slot end time has passed.
/// If slot date is after today, returns false.
bool isClassPassed(int week, String day, String timeStr, [DateTime? currentTime]) {
  final now = currentTime ?? DateTime.now();
  final todayMidnight = DateTime(now.year, now.month, now.day);
  final dayIndex = kWeekDays.indexOf(day);
  if (dayIndex == -1) return false;
  final slotDate = kSemesterStartDate.add(Duration(days: (week - 1) * 7 + dayIndex));
  final slotDay = DateTime(slotDate.year, slotDate.month, slotDate.day);

  if (slotDay.isBefore(todayMidnight)) return true;
  if (slotDay.isAtSameMomentAs(todayMidnight)) {
    final times = parseSlotStartAndEndMinutes(timeStr);
    if (times != null) {
      final nowMin = now.hour * 60 + now.minute;
      return nowMin >= times.$2;
    }
  }
  return false;
}

/// Checks whether a timetable slot in a given semester week, day, and time is currently ongoing.
/// If slot date is today and current time is between slot start and end time, returns true.
bool isClassOngoing(int week, String day, String timeStr, [DateTime? currentTime]) {
  final now = currentTime ?? DateTime.now();
  final todayMidnight = DateTime(now.year, now.month, now.day);
  final dayIndex = kWeekDays.indexOf(day);
  if (dayIndex == -1) return false;
  final slotDate = kSemesterStartDate.add(Duration(days: (week - 1) * 7 + dayIndex));
  final slotDay = DateTime(slotDate.year, slotDate.month, slotDate.day);

  if (slotDay.isAtSameMomentAs(todayMidnight)) {
    final times = parseSlotStartAndEndMinutes(timeStr);
    if (times != null) {
      final nowMin = now.hour * 60 + now.minute;
      return nowMin >= times.$1 && nowMin < times.$2;
    }
  }
  return false;
}


