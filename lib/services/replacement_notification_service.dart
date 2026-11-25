import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/replacement_application.dart';
import 'package:tarumt_portal_1/models/timetable_slot.dart';

class ReplacementNotificationService {
  static final ReplacementNotificationService _instance =
      ReplacementNotificationService._internal();
  factory ReplacementNotificationService() => _instance;
  ReplacementNotificationService._internal();

  static const MethodChannel _channel =
      MethodChannel('tarc.edu.my.tarumt_portal_1/replacement_notifications');

  final Set<String> _notifiedRequestIds = {};
  final Set<String> _scheduledAlarmIds = {};

  /// Request POST_NOTIFICATIONS permission on Android 13+
  Future<bool> requestNotificationPermission() async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final res = await _channel.invokeMethod<bool>('requestNotificationPermission');
        return res ?? true;
      }
    } catch (e) {
      debugPrint('Error requesting notification permission: $e');
    }
    return true;
  }

  /// Trigger lock screen & heads-up pop-up notification on device
  Future<void> showImmediateNotification({
    required String id,
    required String title,
    required String body,
    String? courseCode,
    String? classType,
    String? date,
    String? time,
    String? venue,
  }) async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        await _channel.invokeMethod('showReplacementNotification', {
          'id': id.hashCode.abs(),
          'title': title,
          'body': body,
          'courseCode': courseCode ?? '',
          'classType': classType ?? '',
          'date': date ?? '',
          'time': time ?? '',
          'venue': venue ?? '',
        });
        debugPrint('🔔 [ReplacementNotificationService] Fired device notification: $title');
      }
    } catch (e) {
      debugPrint('Error showing immediate replacement notification: $e');
    }
  }

  /// Schedule exact alarm on device
  Future<void> scheduleAlarmNotification({
    required String id,
    required DateTime triggerTime,
    required String title,
    required String body,
    String? courseCode,
    String? classType,
    String? date,
    String? time,
    String? venue,
  }) async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        await _channel.invokeMethod('scheduleReplacementNotification', {
          'id': id.hashCode.abs(),
          'triggerAtMillis': triggerTime.millisecondsSinceEpoch,
          'title': title,
          'body': body,
          'courseCode': courseCode ?? '',
          'classType': classType ?? '',
          'date': date ?? '',
          'time': time ?? '',
          'venue': venue ?? '',
        });
        debugPrint('⏰ [ReplacementNotificationService] Scheduled notification for: $triggerTime');
      }
    } catch (e) {
      debugPrint('Error scheduling replacement notification: $e');
    }
  }

  /// Parse the start time of a class slot into a DateTime for a given date
  static DateTime? parseSlotStartTime(DateTime date, String timeStr) {
    if (timeStr.isEmpty) return null;
    final reg = RegExp(r'(\d{1,2})[:.](\d{2})\s*([AP]M)?', caseSensitive: false);
    final m = reg.firstMatch(timeStr);
    if (m == null) return null;

    int hour = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    final ampm = m.group(3)?.toUpperCase();

    if (ampm == 'PM' && hour < 12) {
      hour += 12;
    } else if (ampm == 'AM' && hour == 12) {
      hour = 0;
    }

    return DateTime(date.year, date.month, date.day, hour, min);
  }

  /// Check all classes scheduled for TODAY (both original timetable classes and replacement classes)
  /// and trigger / schedule notifications exactly 2 hours before the class start time.
  Future<void> checkAndNotifyTodayClasses({
    required List<dynamic> todaySlots,
    List<ReplacementApplication>? todayReplacements,
    AppUser? user,
  }) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await requestNotificationPermission();

    // 1. Process today's timetable slots (maps or TimetableSlot)
    for (final raw in todaySlots) {
      String slotId = '';
      String timeStr = '';
      String courseCode = '';
      String subject = '';
      String venue = '';
      String classType = 'Class';
      bool isRep = false;

      if (raw is Map<String, dynamic>) {
        slotId = raw['slot_id']?.toString() ?? raw['id']?.toString() ?? '';
        timeStr = raw['time_slot']?.toString() ?? raw['time']?.toString() ?? '';
        subject = raw['subject']?.toString() ?? raw['course_name']?.toString() ?? '';
        courseCode = raw['course_code']?.toString() ?? subject.split(' ').first;
        venue = raw['room']?.toString() ?? raw['venue']?.toString() ?? '';
        classType = raw['type']?.toString() ?? 'Class';
        isRep = raw['isReplacement'] == true ||
            raw['isReplacement'] == 'true' ||
            raw['is_replacement'] == true ||
            raw['is_replacement'] == 'true';
      } else if (raw is TimetableSlot) {
        slotId = raw.slotId ?? '';
        timeStr = raw.time;
        subject = raw.subject;
        courseCode = raw.subject.split(' ').first;
        venue = raw.room;
        classType = raw.type;
        isRep = raw.isReplacement;
      } else {
        continue;
      }

      if (timeStr.isEmpty) continue;

      _evaluateAndNotifySlot(
        now: now,
        today: today,
        id: slotId.isNotEmpty ? slotId : '${courseCode}_$timeStr',
        timeStr: timeStr,
        courseCode: courseCode,
        subject: subject,
        venue: venue,
        classType: classType,
        isReplacement: isRep,
      );
    }

    // 2. Process any approved replacements scheduled for today
    if (todayReplacements != null) {
      final todayIso = DateFormat('yyyy-MM-dd').format(today);
      for (final rep in todayReplacements) {
        final status = rep.status.trim().toLowerCase();
        if (status != 'approved' && !status.contains('approved')) continue;
        if (rep.replacementDate.trim() != todayIso) continue;

        final courseCode = rep.courseCode ?? rep.course.split(' ').first;
        final subject = rep.courseName ?? rep.course;

        _evaluateAndNotifySlot(
          now: now,
          today: today,
          id: 'rep_${rep.id}',
          timeStr: rep.replacementTime,
          courseCode: courseCode,
          subject: subject,
          venue: rep.venue,
          classType: rep.classType,
          isReplacement: true,
        );
      }
    }
  }

  void _evaluateAndNotifySlot({
    required DateTime now,
    required DateTime today,
    required String id,
    required String timeStr,
    required String courseCode,
    required String subject,
    required String venue,
    required String classType,
    required bool isReplacement,
  }) {
    final startDateTime = parseSlotStartTime(today, timeStr);
    if (startDateTime == null) return;

    // Trigger exactly 2 hours before the class starts
    final triggerTime = startDateTime.subtract(const Duration(hours: 2));

    // If the class has already started or ended, skip
    if (now.isAfter(startDateTime)) return;

    final dateStr = DateFormat('yyyy-MM-dd').format(today);
    final notifKey = 'today_class_${id}_$dateStr';

    if (now.isAfter(triggerTime) || now.isAtSameMomentAs(triggerTime)) {
      // Currently within the 2-hour window before class starts
      if (!_notifiedRequestIds.contains(notifKey)) {
        _notifiedRequestIds.add(notifKey);

        final minsUntil = startDateTime.difference(now).inMinutes;
        final timeDesc = minsUntil <= 1
            ? 'starts in 1 min'
            : (minsUntil < 60 ? 'starts in $minsUntil mins' : 'starts in under 2 hours');

        final title = isReplacement
            ? (minsUntil < 60
                ? '📅 Replacement Class Soon: $courseCode ($classType)'
                : '📅 Replacement Class in 2 Hours: $courseCode ($classType)')
            : (minsUntil < 60
                ? '⏰ Class Starting Soon: $courseCode ($classType)'
                : '⏰ Upcoming Class in 2 Hours: $courseCode ($classType)');

        final body = '$subject $timeDesc ($timeStr) at $venue.';

        showImmediateNotification(
          id: id,
          title: title,
          body: body,
          courseCode: courseCode,
          classType: classType,
          date: dateStr,
          time: timeStr,
          venue: venue,
        );
      }
    } else {
      // Class is more than 2 hours away -> Schedule exact alarm for 2 hours before start
      final schedKey = 'sched_${id}_$dateStr';
      if (!_scheduledAlarmIds.contains(schedKey)) {
        _scheduledAlarmIds.add(schedKey);

        final title = isReplacement
            ? '📅 Replacement Class in 2 Hours: $courseCode ($classType)'
            : '⏰ Upcoming Class in 2 Hours: $courseCode ($classType)';
        final body = '$subject starts at $timeStr in $venue.';

        scheduleAlarmNotification(
          id: id,
          triggerTime: triggerTime,
          title: title,
          body: body,
          courseCode: courseCode,
          classType: classType,
          date: dateStr,
          time: timeStr,
          venue: venue,
        );
      }
    }
  }

  /// Backward compatibility: evaluates upcoming replacements with the 2-hour before rule for today's replacements
  Future<List<ReplacementApplication>> checkAndNotifyUpcomingReplacements(
    List<ReplacementApplication> replacements,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayIso = DateFormat('yyyy-MM-dd').format(today);
    final List<ReplacementApplication> todayReplacements = [];

    await requestNotificationPermission();

    for (final rep in replacements) {
      final status = rep.status.trim().toLowerCase();
      if (status != 'approved' && !status.contains('approved')) continue;

      if (rep.replacementDate.trim() == todayIso) {
        todayReplacements.add(rep);
      }
    }

    if (todayReplacements.isNotEmpty) {
      await checkAndNotifyTodayClasses(
        todaySlots: const [],
        todayReplacements: todayReplacements,
      );
    }

    return todayReplacements;
  }
}
