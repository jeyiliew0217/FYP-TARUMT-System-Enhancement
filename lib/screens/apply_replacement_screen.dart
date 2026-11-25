import 'dart:async';
import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/replacement_application.dart';
import 'package:tarumt_portal_1/models/timetable_slot.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/firebase_realtime_service.dart';
import 'package:tarumt_portal_1/services/timetable_export_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/utils/academic_calendar.dart';

class StaffClassClash {
  final String subject;
  final String time;
  final String room;
  final String group;
  final String type;
  final bool isReplacement;
  final String? status;

  const StaffClassClash({
    required this.subject,
    required this.time,
    required this.room,
    required this.group,
    required this.type,
    this.isReplacement = false,
    this.status,
  });
}

class StaffClassSessionOption {
  final String id;
  final String day;
  final TimetableSlot slot;
  final String displayLabel;
  final bool isPassed;
  final bool hasPendingApplication;
  final String? pendingRequestId;
  final bool hasApprovedApplication;
  final String? approvedRequestId;
  final ReplacementApplication? approvedReplacement;

  const StaffClassSessionOption({
    required this.id,
    required this.day,
    required this.slot,
    required this.displayLabel,
    required this.isPassed,
    this.hasPendingApplication = false,
    this.pendingRequestId,
    this.hasApprovedApplication = false,
    this.approvedRequestId,
    this.approvedReplacement,
  });

  bool get isDisabled => isPassed || hasPendingApplication || hasApprovedApplication;
}

class ApplyReplacementScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;
  final TimetableSlot? initialSlot;
  final String? initialDay;
  final int initialWeek;
  final Map<String, List<TimetableSlot>> userTimetable;
  final List<ReplacementApplication> existingReplacements;

  const ApplyReplacementScreen({
    super.key,
    required this.user,
    required this.theme,
    this.initialSlot,
    this.initialDay,
    required this.initialWeek,
    required this.userTimetable,
    required this.existingReplacements,
  });

  @override
  State<ApplyReplacementScreen> createState() => _ApplyReplacementScreenState();
}

class _ApplyReplacementScreenState extends State<ApplyReplacementScreen> {
  String? _selectedCourseSubject;
  late int _selectedWeek;
  String? _selectedSessionId;
  TimetableSlot? _selectedSlot;
  String _selectedDay = '';

  final TextEditingController _reasonController = TextEditingController();
  final TextEditingController _repDateController = TextEditingController();
  final TextEditingController _repTimeController = TextEditingController();
  final TextEditingController _venueController = TextEditingController();
  String? _attachedFileName;
  String? _attachedFileBase64;
  bool _isSubmitting = false;
  late List<ReplacementApplication> _replacements;

  @override
  void initState() {
    super.initState();
    _replacements = List.from(widget.existingReplacements);
    _selectedWeek = widget.initialWeek;

    final uniqueCourses = _getStaffUniqueCourses();

    if (widget.initialSlot != null) {
      _selectedSlot = widget.initialSlot;
      _selectedDay = widget.initialDay ?? 'Monday';
      _selectedCourseSubject = _selectedSlot!.subject.trim();
      _selectedSessionId = '$_selectedDay-${_selectedSlot!.time}-${_selectedSlot!.classGroup ?? ""}-${_selectedSlot!.slotId ?? ""}';

      _syncFormForSelectedSession(_selectedSlot!, _selectedDay, _selectedWeek);
    } else {
      if (uniqueCourses.isNotEmpty) {
        _selectedCourseSubject = uniqueCourses.first;
        var sessions = _getSessionsForCourseAndWeek(_selectedCourseSubject, _selectedWeek);
        // If current week's sessions are all passed or disabled, look for upcoming weeks with available sessions
        if (sessions.isEmpty || sessions.every((s) => s.isDisabled)) {
          for (int w = _selectedWeek + 1; w <= 7; w++) {
            final nextSessions = _getSessionsForCourseAndWeek(_selectedCourseSubject, w);
            if (nextSessions.any((s) => !s.isDisabled)) {
              _selectedWeek = w;
              sessions = nextSessions;
              break;
            }
          }
        }
        if (sessions.isNotEmpty) {
          final defaultSession = sessions.firstWhere((s) => !s.isDisabled, orElse: () => sessions.first);
          _selectedSessionId = defaultSession.id;
          _selectedSlot = defaultSession.slot;
          _selectedDay = defaultSession.day;
          _syncFormForSelectedSession(_selectedSlot!, _selectedDay, _selectedWeek);
        }
      }
    }
    _startListeningReplacements();
  }

  StreamSubscription<List<ReplacementApplication>>? _repSubscription;

  void _startListeningReplacements() {
    _repSubscription?.cancel();
    _repSubscription = FirebaseRealtimeService.streamReplacementRequests(
      userId: widget.user.id,
    ).listen((replacements) {
      if (mounted) {
        setState(() {
          _replacements = replacements;
        });
      }
    }, onError: (e) {
      debugPrint('Firestore replacements stream fallback: $e');
      _refreshData();
    });
  }

  Future<void> _refreshData() async {
    try {
      final updatedRaw = await ApiService.getReplacementRequests(userId: widget.user.id);
      if (mounted) {
        setState(() {
          _replacements = updatedRaw
              .map((r) => ReplacementApplication.fromJson(r as Map<String, dynamic>))
              .toList();
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _repSubscription?.cancel();
    _reasonController.dispose();
    _repDateController.dispose();
    _repTimeController.dispose();
    _venueController.dispose();
    super.dispose();
  }

  ReplacementApplication? _getPendingReplacementForSession(TimetableSlot slot, String day, int week) {
    for (final rep in _replacements) {
      final s = rep.status.trim().toLowerCase();
      final isPending = s == 'pending' || (s.contains('pending') && !s.contains('cancel'));
      if (!isPending) continue;

      final repWeek = rep.weekNumber;
      final origWeekStr = rep.origWeek ?? '';
      final matchesWeek = (repWeek == week) || origWeekStr.contains('Week $week');
      if (!matchesWeek) continue;

      final matchesSlotId = (rep.slotId != null && slot.slotId != null && rep.slotId == slot.slotId);
      final matchesSubject = rep.course.toLowerCase().contains(slot.subject.toLowerCase().split(' ').first);
      final matchesTime = rep.origTime.trim() == slot.time.trim();
      final matchesDay = rep.origDate.toLowerCase().contains(day.toLowerCase());

      if (matchesSlotId || (matchesSubject && matchesTime && matchesDay)) {
        return rep;
      }
    }
    return null;
  }

  ReplacementApplication? _getApprovedReplacementForSession(TimetableSlot slot, String day, int week) {
    for (final rep in _replacements) {
      final s = rep.status.trim().toLowerCase();
      final isApproved = s == 'approved';
      if (!isApproved) continue;

      final repWeek = rep.weekNumber;
      final origWeekStr = rep.origWeek ?? '';
      final matchesWeek = (repWeek == week) || origWeekStr.contains('Week $week');
      if (!matchesWeek) continue;

      final matchesSlotId = (rep.slotId != null && slot.slotId != null && rep.slotId == slot.slotId);
      final matchesSubject = rep.course.toLowerCase().contains(slot.subject.toLowerCase().split(' ').first);
      final matchesTime = rep.origTime.trim() == slot.time.trim();
      final matchesDay = rep.origDate.toLowerCase().contains(day.toLowerCase());

      if (matchesSlotId || (matchesSubject && matchesTime && matchesDay)) {
        return rep;
      }
    }
    return null;
  }

  List<String> _getStaffUniqueCourses() {
    final Set<String> courses = {};
    for (final day in kWeekDays) {
      final slots = widget.userTimetable[day] ?? [];
      for (final s in slots) {
        if (s.subject.trim().isNotEmpty) {
          courses.add(s.subject.trim());
        }
      }
    }
    final list = courses.toList()..sort();
    return list;
  }

  List<StaffClassSessionOption> _getSessionsForCourseAndWeek(String? courseSubject, int week) {
    if (courseSubject == null || courseSubject.isEmpty) return [];
    final List<StaffClassSessionOption> list = [];
    for (final day in kWeekDays) {
      final slots = widget.userTimetable[day] ?? [];
      for (final s in slots) {
        if (s.subject.trim() == courseSubject.trim()) {
          final passed = isClassPassed(week, day, s.time);
          final pendingRep = _getPendingReplacementForSession(s, day, week);
          final approvedRep = _getApprovedReplacementForSession(s, day, week);
          final hasPending = pendingRep != null;
          final hasApproved = approvedRep != null;

          String statusSuffix = '';
          if (passed) {
            statusSuffix = ' (Passed)';
          } else if (hasPending) {
            statusSuffix = ' [Pending: ${pendingRep.id}]';
          } else if (hasApproved) {
            statusSuffix = ' [Approved: ${approvedRep.id}] (Disabled)';
          }

          final timeDisplay = TimetableExportService.formatClassTimeRange(s.time);
          final label = '$day $timeDisplay (${s.type})${s.classGroup != null ? " · Group ${s.classGroup}" : ""} · Room: ${s.room}$statusSuffix';
          list.add(StaffClassSessionOption(
            id: '$day-${s.time}-${s.classGroup ?? ""}-${s.slotId ?? ""}',
            day: day,
            slot: s,
            displayLabel: label,
            isPassed: passed,
            hasPendingApplication: hasPending,
            pendingRequestId: pendingRep?.id,
            hasApprovedApplication: hasApproved,
            approvedRequestId: approvedRep?.id,
            approvedReplacement: approvedRep,
          ));
        }
      }
    }
    return list;
  }

  void _syncFormForSelectedSession(TimetableSlot slot, String day, int week) {
    _venueController.text = slot.room;
    _repTimeController.text = slot.time;

    final dayIndex = kWeekDays.indexOf(day);
    final slotDate = kSemesterStartDate.add(
      Duration(days: (week - 1) * 7 + (dayIndex != -1 ? dayIndex : 0)),
    );
    final now = DateTime.now();
    DateTime suggestedDate = slotDate;
    if (suggestedDate.isBefore(now)) {
      suggestedDate = now.add(const Duration(days: 1));
    }
    _repDateController.text = DateFormat('yyyy-MM-dd').format(suggestedDate);
  }

  void _onCourseSubjectChanged(String? newCourse) {
    if (newCourse == null || newCourse == _selectedCourseSubject) return;
    setState(() {
      _selectedCourseSubject = newCourse;
      final sessions = _getSessionsForCourseAndWeek(_selectedCourseSubject, _selectedWeek);
      if (sessions.isNotEmpty) {
        final defaultSession = sessions.firstWhere((s) => !s.isDisabled, orElse: () => sessions.first);
        _selectedSessionId = defaultSession.id;
        _selectedSlot = defaultSession.slot;
        _selectedDay = defaultSession.day;
        _syncFormForSelectedSession(_selectedSlot!, _selectedDay, _selectedWeek);
      } else {
        _selectedSessionId = null;
        _selectedSlot = null;
        _selectedDay = '';
      }
    });
  }

  void _onSemesterWeekChanged(int? newWeek) {
    if (newWeek == null || newWeek == _selectedWeek) return;
    setState(() {
      _selectedWeek = newWeek;
      final sessions = _getSessionsForCourseAndWeek(_selectedCourseSubject, _selectedWeek);
      if (sessions.isNotEmpty) {
        final found = sessions.firstWhere(
          (s) => s.id == _selectedSessionId && !s.isDisabled,
          orElse: () => sessions.firstWhere((s) => !s.isDisabled, orElse: () => sessions.first),
        );
        _selectedSessionId = found.id;
        _selectedSlot = found.slot;
        _selectedDay = found.day;
        _syncFormForSelectedSession(_selectedSlot!, _selectedDay, _selectedWeek);
      } else {
        _selectedSessionId = null;
        _selectedSlot = null;
        _selectedDay = '';
      }
    });
  }

  void _onSessionChanged(String? newSessionId) {
    if (newSessionId == null || newSessionId == _selectedSessionId) return;
    final sessions = _getSessionsForCourseAndWeek(_selectedCourseSubject, _selectedWeek);
    final found = sessions.firstWhere((s) => s.id == newSessionId, orElse: () => sessions.first);
    if (found.isDisabled) return;
    setState(() {
      _selectedSessionId = found.id;
      _selectedSlot = found.slot;
      _selectedDay = found.day;
      _syncFormForSelectedSession(_selectedSlot!, _selectedDay, _selectedWeek);
    });
  }

  Future<void> _pickReplacementDate(BuildContext context) async {
    final now = DateTime.now();
    DateTime initial = now;
    try {
      if (_repDateController.text.trim().isNotEmpty) {
        initial = DateFormat('yyyy-MM-dd').parseStrict(_repDateController.text.trim());
      }
    } catch (_) {}

    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: now,
      lastDate: kSemesterStartDate.add(const Duration(days: 7 * kTotalSemesterWeeks + 14)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: widget.theme.primary,
              onPrimary: Colors.white,
              onSurface: const Color(0xFF0F1F3D),
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _repDateController.text = DateFormat('yyyy-MM-dd').format(picked);
      });
    }
  }

  Future<void> _pickReplacementTime(BuildContext context, int durationMinutes) async {
    final currentStartMin = TimetableExportService.getStartMinutes(_repTimeController.text);
    final initialHour = currentStartMin > 0 ? (currentStartMin ~/ 60) % 24 : 14;
    final initialMinute = currentStartMin > 0 ? currentStartMin % 60 : 0;

    final durLabel = durationMinutes % 60 == 0
        ? '${durationMinutes ~/ 60} hour${durationMinutes ~/ 60 > 1 ? "s" : ""}'
        : '$durationMinutes mins';

    final pickedStart = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initialHour, minute: initialMinute),
      helpText: 'Select Replacement Start Time ($durLabel duration)',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary: widget.theme.primary,
              onPrimary: Colors.white,
              onSurface: const Color(0xFF0F1F3D),
            ),
          ),
          child: child!,
        );
      },
    );

    if (pickedStart != null) {
      final startMin = pickedStart.hour * 60 + pickedStart.minute;
      final endMin = (startMin + durationMinutes) % (24 * 60);
      final endHour = endMin ~/ 60;
      final endMinute = endMin % 60;

      final sH = pickedStart.hour.toString().padLeft(2, '0');
      final sM = pickedStart.minute.toString().padLeft(2, '0');
      final eH = endHour.toString().padLeft(2, '0');
      final eM = endMinute.toString().padLeft(2, '0');
      setState(() {
        _repTimeController.text = '$sH:$sM - $eH:$eM';
      });
    }
  }

  StaffClassClash? _checkStaffConflict({
    required String dateStr,
    required String timeStr,
    required TimetableSlot? slotBeingReplaced,
    required int originalSlotWeek,
  }) {
    final repDate = TimetableExportService.parseDate(dateStr);
    if (repDate == null) return null;

    final match = RegExp(r'^\s*(\d{1,2})[:.](\d{2})\s*-\s*(\d{1,2})[:.](\d{2})\s*$').firstMatch(timeStr);
    if (match == null) return null;
    final sH = int.parse(match.group(1)!);
    final sM = int.parse(match.group(2)!);
    final eH = int.parse(match.group(3)!);
    final eM = int.parse(match.group(4)!);
    final propStart = sH * 60 + sM;
    final propEnd = eH * 60 + eM;
    if (propEnd <= propStart) return null;

    final repWeek = getCurrentSemesterWeek(repDate);
    final dayIndex = repDate.weekday - 1;

    // 1. Check resolved timetable for the academic week of repDate
    if (dayIndex >= 0 && dayIndex < kWeekDays.length) {
      final dayName = kWeekDays[dayIndex];
      final resolvedWeek = TimetableExportService.resolveWeekSchedule(
        week: repWeek,
        userTimetable: widget.userTimetable,
        replacements: _replacements,
        user: widget.user,
      );

      final daySchedule = resolvedWeek.firstWhere(
        (d) => d.day == dayName,
        orElse: () => WeekDaySchedule(
          day: dayName,
          date: repDate,
          dateStr: '',
          slots: const [],
        ),
      );

      for (final slot in daySchedule.slots) {
        if (slot.isOriginalReplaced) continue;

        final sStart = TimetableExportService.getStartMinutes(slot.time);
        final sEnd = TimetableExportService.getEndMinutes(slot.time, sStart);

        if (propStart < sEnd && propEnd > sStart) {
          if (slotBeingReplaced != null &&
              slot.slotId != null &&
              slot.slotId == slotBeingReplaced.slotId &&
              repWeek == originalSlotWeek) {
            return StaffClassClash(
              subject: slot.subject,
              time: slot.time,
              room: slot.room,
              group: slot.classGroup ?? '',
              type: slot.type,
              isReplacement: false,
            );
          }

          return StaffClassClash(
            subject: slot.subject,
            time: slot.time,
            room: slot.room,
            group: slot.classGroup ?? '',
            type: slot.type,
            isReplacement: slot.isReplacement,
          );
        }
      }
    }

    // 2. Check pending replacements submitted by this staff member on the same date
    for (final rep in _replacements) {
      final statusLower = rep.status.trim().toLowerCase();
      if (statusLower == 'rejected') continue;

      final parsed = TimetableExportService.parseDate(rep.replacementDate);
      if (parsed != null &&
          parsed.year == repDate.year &&
          parsed.month == repDate.month &&
          parsed.day == repDate.day) {
        final rStart = TimetableExportService.getStartMinutes(rep.replacementTime);
        final rEnd = TimetableExportService.getEndMinutes(rep.replacementTime, rStart);

        if (propStart < rEnd && propEnd > rStart) {
          return StaffClassClash(
            subject: rep.course,
            time: rep.replacementTime,
            room: rep.venue,
            group: rep.group,
            type: rep.classType,
            isReplacement: true,
            status: rep.status,
          );
        }
      }
    }

    return null;
  }

  Future<void> _handleSubmit() async {
    final chosenSlot = _selectedSlot;
    final chosenDay = _selectedDay;

    if (chosenSlot == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('Please select a valid class session to replace.'),
        ),
      );
      return;
    }

    if (isClassPassed(_selectedWeek, chosenDay, chosenSlot.time)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('Cannot apply replacement for classes that have already passed.'),
        ),
      );
      return;
    }

    final pendingApp = _getPendingReplacementForSession(chosenSlot, chosenDay, _selectedWeek);
    if (pendingApp != null) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFEF3C7),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.pending_actions_rounded, color: Color(0xFFD97706), size: 44),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Application Already Pending',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F1F3D),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'This session (${chosenSlot.subject}, $chosenDay ${chosenSlot.time}, Week $_selectedWeek) already has a pending replacement application (${pendingApp.id}).\n\nYou cannot submit multiple replacement applications for the same original session while one is pending review.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.4),
                ),
              ],
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                child: const Text('Back to Form'),
              ),
            ),
          ],
        ),
      );
      return;
    }

    final approvedApp = _getApprovedReplacementForSession(chosenSlot, chosenDay, _selectedWeek);
    if (approvedApp != null) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF1F5F9),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF64748B), size: 44),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Replacement Already Approved',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F1F3D),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'This original session (${chosenSlot.subject}, $chosenDay ${chosenSlot.time}, Week $_selectedWeek) has already been approved for replacement (${approvedApp.id}) to ${approvedApp.replacementDate} (${approvedApp.replacementTime}) at ${approvedApp.venue}.\n\nDuplicate replacement applications for an already approved class session are not allowed.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.4),
                ),
              ],
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF64748B),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                child: const Text('Back to Form'),
              ),
            ),
          ],
        ),
      );
      return;
    }

    if (_attachedFileName == null || _attachedFileName!.trim().isEmpty ||
        _attachedFileBase64 == null || _attachedFileBase64!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('A supporting document (image or PDF) is required.'),
        ),
      );
      return;
    }

    final reason = _reasonController.text.trim();
    final repDate = _repDateController.text.trim();
    final repTime = _repTimeController.text.trim();
    final venue = _venueController.text.trim();

    final clash = _checkStaffConflict(
      dateStr: repDate,
      timeStr: repTime,
      slotBeingReplaced: chosenSlot,
      originalSlotWeek: _selectedWeek,
    );

    if (clash != null) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFEE2E2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.event_busy_rounded, color: Color(0xFFDC2626), size: 44),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Schedule Conflict',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F1F3D),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Cannot submit application because you already have another class scheduled on $repDate ($repTime):\n\n• ${clash.subject}\n• Time: ${clash.time}\n• Group: ${clash.group}\n• Venue: ${clash.room}\n\nPlease choose another date or time.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.4),
                ),
              ],
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                child: const Text('Back to Edit'),
              ),
            ),
          ],
        ),
      );
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isSubmitting = true);

    final dayIndex = kWeekDays.indexOf(chosenDay);
    final slotDate = kSemesterStartDate.add(
      Duration(days: (_selectedWeek - 1) * 7 + (dayIndex != -1 ? dayIndex : 0)),
    );
    final origDateFormatted = DateFormat('yyyy-MM-dd').format(slotDate);

    String? createdRequestId;
    String? errorMsg;

    final parsedCode = chosenSlot.subject.split(' ').first;
    String cleanCourseTitle = chosenSlot.subject.replaceFirst(parsedCode, '').trim();
    cleanCourseTitle = cleanCourseTitle.replaceAll(RegExp(r'^[-:\s]+'), '');

    try {
      createdRequestId = await ApiService.createReplacementRequest(
        userId: widget.user.id,
        slotId: chosenSlot.slotId,
        weekNumber: _selectedWeek,
        staffName: widget.user.name,
        courseCode: parsedCode,
        courseName: cleanCourseTitle.isNotEmpty ? cleanCourseTitle : chosenSlot.subject,
        originalDate: origDateFormatted,
        originalTime: chosenSlot.time,
        replacementDate: repDate,
        replacementTime: repTime,
        venue: venue,
        reason: reason,
        fileName: _attachedFileName,
        documentData: _attachedFileBase64,
        status: 'Pending',
      );

      // Real-time sync to Cloud Firestore with exact same requestId
      try {
        await FirebaseRealtimeService.createReplacementRequest(
          requestId: createdRequestId,
          userId: widget.user.id,
          slotId: chosenSlot.slotId ?? '',
          weekNumber: _selectedWeek,
          staffName: widget.user.name,
          courseCode: parsedCode,
          courseName: cleanCourseTitle.isNotEmpty ? cleanCourseTitle : chosenSlot.subject,
          originalDate: origDateFormatted,
          originalTime: chosenSlot.time,
          originalVenue: chosenSlot.room,
          replacementDate: repDate,
          replacementTime: repTime,
          venue: venue,
          reason: reason,
          supportingDocument: _attachedFileName,
          documentData: _attachedFileBase64,
        );
      } catch (fbErr) {
        debugPrint('Firestore replacement sync non-fatal: $fbErr');
      }
    } catch (e) {
      createdRequestId = null;
      errorMsg = e.toString().replaceFirst('Exception: ', '');
    }

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (createdRequestId != null) {
      final nowFormatted = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
      final isPdf = _attachedFileName != null && _attachedFileName!.toLowerCase().endsWith('.pdf');
      final newApp = ReplacementApplication(
        id: createdRequestId,
        slotId: chosenSlot.slotId,
        weekNumber: _selectedWeek,
        course: chosenSlot.subject,
        courseCode: parsedCode,
        courseName: cleanCourseTitle.isNotEmpty ? cleanCourseTitle : chosenSlot.subject,
        staffName: widget.user.name,
        origWeek: 'Week $_selectedWeek (${getWeekDateRange(_selectedWeek)})',
        origDate: '$chosenDay ($origDateFormatted)',
        origTime: chosenSlot.time,
        origVenue: chosenSlot.room,
        classType: chosenSlot.type,
        group: chosenSlot.classGroup ?? 'RSW2G1',
        reason: reason,
        replacementDate: repDate,
        replacementTime: repTime,
        venue: venue,
        fileName: _attachedFileName,
        pdfDocument: isPdf ? _attachedFileName : null,
        documentData: _attachedFileBase64,
        status: 'Pending',
        reviewedBy: 'Unreviewed',
        createdAt: nowFormatted,
        updatedAt: nowFormatted,
      );

      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (succCtx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFDCFCE7),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 48),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Application Submitted!',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F1F3D),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your replacement application has been successfully submitted and stored for admin review.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.4),
                ),
              ],
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(succCtx);
                  Navigator.pop(context, newApp);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.theme.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                child: const Text('OK'),
              ),
            ),
          ],
        ),
      );
    } else {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (failCtx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFEE2E2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 48),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Submission Failed',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F1F3D),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  errorMsg ?? 'Failed to submit replacement application. Please check your inputs and try again.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.4),
                ),
              ],
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(failCtx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                child: const Text('Edit Application'),
              ),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final uniqueCourses = _getStaffUniqueCourses();
    final availableSessions = _getSessionsForCourseAndWeek(_selectedCourseSubject, _selectedWeek);

    final currentSlot = _selectedSlot;
    final origStartMin = currentSlot != null ? TimetableExportService.getStartMinutes(currentSlot.time) : 0;
    final origEndMin = currentSlot != null ? TimetableExportService.getEndMinutes(currentSlot.time, origStartMin) : 120;
    final expectedDurationMin = (origEndMin - origStartMin) > 0 ? (origEndMin - origStartMin) : 120;
    final durationHoursStr = expectedDurationMin % 60 == 0
        ? '${expectedDurationMin ~/ 60} hour${expectedDurationMin ~/ 60 > 1 ? "s" : ""}'
        : '$expectedDurationMin mins';

    final isSlotPassed = currentSlot != null && _selectedDay.isNotEmpty && isClassPassed(_selectedWeek, _selectedDay, currentSlot.time);

    // Real-time validation checks for remarking columns and disabling button
    String? dateError;
    final repDateVal = _repDateController.text.trim();
    if (repDateVal.isEmpty) {
      dateError = 'Proposed replacement date is required';
    } else {
      try {
        final parsed = DateFormat('yyyy-MM-dd').parseStrict(repDateVal);
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        if (parsed.isBefore(today)) {
          dateError = 'Replacement date cannot be in the past';
        }
      } catch (_) {
        dateError = 'Invalid date format (use YYYY-MM-DD)';
      }
    }

    String? timeError;
    final repTimeVal = _repTimeController.text.trim();
    if (repTimeVal.isEmpty) {
      timeError = 'Proposed replacement time is required';
    } else {
      final match = RegExp(r'^\s*(\d{1,2})[:.](\d{2})\s*-\s*(\d{1,2})[:.](\d{2})\s*$').firstMatch(repTimeVal);
      if (match == null) {
        timeError = 'Invalid format. Use HH:MM - HH:MM (e.g. 14:00 - 16:00)';
      } else {
        final sH = int.parse(match.group(1)!);
        final sM = int.parse(match.group(2)!);
        final eH = int.parse(match.group(3)!);
        final eM = int.parse(match.group(4)!);
        final sMin = sH * 60 + sM;
        final eMin = eH * 60 + eM;
        if (eMin <= sMin) {
          timeError = 'End time must be after start time';
        } else if (eMin - sMin != expectedDurationMin) {
          final actHours = (eMin - sMin) % 60 == 0
              ? '${(eMin - sMin) ~/ 60} hour${(eMin - sMin) ~/ 60 > 1 ? "s" : ""}'
              : '${eMin - sMin} mins';
          timeError = 'Duration must be $durationHoursStr (currently $actHours)';
        }
      }
    }

    String? reasonError;
    if (_reasonController.text.trim().isEmpty) {
      reasonError = 'Reason for application is required';
    }

    String? venueError;
    if (_venueController.text.trim().isEmpty) {
      venueError = 'Proposed venue is required';
    }

    // Schedule Conflict Detection
    StaffClassClash? clashConflict;
    if (dateError == null && timeError == null) {
      clashConflict = _checkStaffConflict(
        dateStr: repDateVal,
        timeStr: repTimeVal,
        slotBeingReplaced: currentSlot,
        originalSlotWeek: _selectedWeek,
      );

      if (clashConflict != null) {
        timeError = 'Schedule clash: ${clashConflict.subject} (${clashConflict.time})';
      }
    }

    final pendingRep = currentSlot != null
        ? _getPendingReplacementForSession(currentSlot, _selectedDay, _selectedWeek)
        : null;
    final bool hasPendingApplication = pendingRep != null;

    final approvedRep = currentSlot != null
        ? _getApprovedReplacementForSession(currentSlot, _selectedDay, _selectedWeek)
        : null;
    final bool hasApprovedApplication = approvedRep != null;
    final bool isFormDisabled = hasApprovedApplication;

    if (isFormDisabled) {
      dateError = null;
      timeError = null;
      reasonError = null;
      venueError = null;
    }

    final bool hasSupportingDoc = _attachedFileName != null &&
        _attachedFileName!.trim().isNotEmpty &&
        _attachedFileBase64 != null &&
        _attachedFileBase64!.trim().isNotEmpty;

    final bool isFormValid = currentSlot != null &&
        !isSlotPassed &&
        !hasPendingApplication &&
        !hasApprovedApplication &&
        hasSupportingDoc &&
        dateError == null &&
        timeError == null &&
        reasonError == null &&
        venueError == null;

    return Scaffold(
      backgroundColor: const Color(0xFFFBF9F4),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Color(0xFF0F1F3D)),
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
        ),
        title: const Text(
          'Apply Class Replacement',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F1F3D),
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: const Color(0xFFE5DEC9), height: 1),
        ),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshData,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ─── 1. TARGET ORIGINAL CLASS SELECTION ──────────────────
                  const Text(
                    'TARGET ORIGINAL CLASS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(height: 8),

                  // 1.1 Course Subject Dropdown
                  const Text(
                    'COURSE SUBJECT *',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: _selectedCourseSubject,
                        icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF64748B)),
                        items: uniqueCourses.map((c) {
                          return DropdownMenuItem<String>(
                            value: c,
                            child: Row(
                              children: [
                                const Icon(Icons.menu_book_rounded, size: 18, color: Color(0xFF64748B)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    c,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D)),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: _isSubmitting ? null : _onCourseSubjectChanged,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 1.2 Semester Week Dropdown
                  const Text(
                    'SEMESTER WEEK *',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        isExpanded: true,
                        value: _selectedWeek,
                        icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF64748B)),
                        items: List.generate(kTotalSemesterWeeks, (i) => i + 1).map((w) {
                          return DropdownMenuItem<int>(
                            value: w,
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_month_outlined, size: 18, color: Color(0xFF64748B)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Week $w (${getWeekDateRange(w)})',
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D)),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: _isSubmitting ? null : _onSemesterWeekChanged,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 1.3 Classes of the Specific Course Subject on the Specific Week
                  const Text(
                    'CLASS SESSION ON SELECTED WEEK *',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (availableSessions.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: const Text(
                        'No class sessions scheduled for this course in the timetable.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                      decoration: BoxDecoration(
                        color: hasApprovedApplication ? const Color(0xFFF1F5F9) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: hasApprovedApplication ? const Color(0xFFCBD5E1) : const Color(0xFFD4C9B4)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: availableSessions.any((s) => s.id == _selectedSessionId)
                              ? _selectedSessionId
                              : availableSessions.first.id,
                          icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF64748B)),
                          items: availableSessions.map((session) {
                            return DropdownMenuItem<String>(
                              value: session.id,
                              enabled: !session.isDisabled,
                              child: Row(
                                children: [
                                  Icon(
                                    session.hasApprovedApplication
                                        ? Icons.check_circle_outline_rounded
                                        : (session.hasPendingApplication
                                            ? Icons.hourglass_top_rounded
                                            : Icons.access_time_rounded),
                                    size: 18,
                                    color: session.hasApprovedApplication
                                        ? const Color(0xFF94A3B8)
                                        : (session.hasPendingApplication
                                            ? const Color(0xFFD97706)
                                            : (session.isPassed ? const Color(0xFF94A3B8) : const Color(0xFF64748B))),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      session.displayLabel,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: session.hasApprovedApplication
                                            ? const Color(0xFF94A3B8)
                                            : (session.hasPendingApplication
                                                ? const Color(0xFFB45309)
                                                : (session.isPassed ? const Color(0xFF94A3B8) : const Color(0xFF0F1F3D))),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                          onChanged: _isSubmitting ? null : _onSessionChanged,
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),

                  // 1.4 Selected Class Card Preview
                  if (currentSlot != null) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isSlotPassed
                            ? const Color(0xFFFEF2F2)
                            : (hasApprovedApplication
                                ? const Color(0xFFF1F5F9)
                                : (hasPendingApplication ? const Color(0xFFFFFBEB) : Colors.white)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSlotPassed
                              ? const Color(0xFFFCA5A5)
                              : (hasApprovedApplication
                                  ? const Color(0xFFCBD5E1)
                                  : (hasPendingApplication ? const Color(0xFFFDE68A) : const Color(0xFFD4C9B4))),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  currentSlot.subject,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F1F3D),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: hasApprovedApplication
                                      ? const Color(0xFF94A3B8)
                                      : TimetableSlot.getColorForType(currentSlot.type),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  currentSlot.type,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '📅 Original Session: $_selectedDay, ${TimetableExportService.formatClassTimeRange(currentSlot.time)} (Duration: $durationHoursStr)',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '👥 Group: ${currentSlot.classGroup ?? "RSW2G1"}  ·  📍 Room: ${currentSlot.room}',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                          ),
                          if (isSlotPassed) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFDC2626)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'This class has already passed in Week $_selectedWeek and cannot be replaced. Please select an upcoming class or another week.',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF991B1B),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (hasPendingApplication) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: const Color(0xFFFDE68A)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.hourglass_top_rounded, size: 16, color: Color(0xFFB45309)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'A replacement application (${pendingRep.id}) for this original class session is already pending admin review. You cannot submit another replacement application for this same original session until the pending application is resolved.',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF92400E),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (hasApprovedApplication) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE2E8F0),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.check_circle_outline_rounded, size: 16, color: Color(0xFF64748B)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'This original class session has already been APPROVED for replacement (${approvedRep.id}) to ${approvedRep.replacementDate} (${approvedRep.replacementTime}) at ${approvedRep.venue}. Duplicate replacement applications for an approved class session are disabled.',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // ─── 2 TO 5: FORM INPUT SECTIONS (DISABLED IF SESSION ALREADY APPROVED) ───
                  AbsorbPointer(
                    absorbing: isFormDisabled,
                    child: Opacity(
                      opacity: isFormDisabled ? 0.6 : 1.0,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // ─── 2. PROPOSED REPLACEMENT SCHEDULE ─────────────────────
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isFormDisabled ? const Color(0xFFF1F5F9) : const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: isFormDisabled ? const Color(0xFFCBD5E1) : const Color(0xFFBBF7D0)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.calendar_today, size: 15, color: isFormDisabled ? const Color(0xFF64748B) : const Color(0xFF166534)),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'PROPOSED REPLACEMENT SCHEDULE',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: isFormDisabled ? const Color(0xFF64748B) : const Color(0xFF166534),
                                          fontFamily: 'monospace',
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),

                                // Proposed Replacement Date
                                Text(
                                  'PROPOSED REPLACEMENT DATE *',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: isFormDisabled ? const Color(0xFF64748B) : const Color(0xFF166534),
                                    fontFamily: 'monospace',
                                  ),
                                ),
                                const SizedBox(height: 6),
                                InkWell(
                                  onTap: (isFormDisabled || _isSubmitting) ? null : () => _pickReplacementDate(context),
                                  borderRadius: BorderRadius.circular(8),
                                  child: IgnorePointer(
                                    child: TextFormField(
                                      controller: _repDateController,
                                      enabled: !isFormDisabled,
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: isFormDisabled ? const Color(0xFFF8FAFC) : Colors.white,
                                        hintText: 'YYYY-MM-DD',
                                        errorText: dateError,
                                        errorStyle: const TextStyle(fontSize: 11, color: Color(0xFFDC2626)),
                                        prefixIcon: const Icon(Icons.event, size: 20, color: Color(0xFF64748B)),
                                        suffixIcon: const Icon(Icons.arrow_drop_down, color: Color(0xFF64748B)),
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(8),
                                          borderSide: BorderSide(
                                            color: dateError != null ? const Color(0xFFDC2626) : const Color(0xFFD4C9B4),
                                          ),
                                        ),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(8),
                                          borderSide: BorderSide(
                                            color: dateError != null ? const Color(0xFFDC2626) : const Color(0xFFD4C9B4),
                                          ),
                                        ),
                                        disabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(8),
                                          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // Proposed Replacement Time
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      'PROPOSED REPLACEMENT TIME *',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: isFormDisabled ? const Color(0xFF64748B) : const Color(0xFF166534),
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isFormDisabled ? const Color(0xFFE2E8F0) : const Color(0xFFDCFCE7),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        '$durationHoursStr (Fixed duration)',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: isFormDisabled ? const Color(0xFF64748B) : const Color(0xFF166534),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                TextFormField(
                                  controller: _repTimeController,
                                  enabled: !isFormDisabled,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    filled: true,
                                    fillColor: isFormDisabled ? const Color(0xFFF8FAFC) : Colors.white,
                                    hintText: 'HH:MM - HH:MM',
                                    errorText: timeError,
                                    errorMaxLines: 2,
                                    errorStyle: const TextStyle(fontSize: 11, color: Color(0xFFDC2626)),
                                    prefixIcon: const Icon(Icons.access_time, size: 20, color: Color(0xFF64748B)),
                                    suffixIcon: IconButton(
                                      icon: const Icon(Icons.schedule_rounded, color: Color(0xFF64748B)),
                                      tooltip: 'Pick Start Time ($durationHoursStr duration)',
                                      onPressed: (isFormDisabled || _isSubmitting) ? null : () => _pickReplacementTime(context, expectedDurationMin),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                        color: timeError != null ? const Color(0xFFDC2626) : const Color(0xFFD4C9B4),
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                        color: timeError != null ? const Color(0xFFDC2626) : const Color(0xFFD4C9B4),
                                      ),
                                    ),
                                    disabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Tap the clock icon to select start time (end time will automatically match the $durationHoursStr class duration).',
                                  style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                                ),

                                if (clashConflict != null) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEE2E2),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0xFFFCA5A5)),
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFDC2626)),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Schedule Clash: You already have another class \'${clashConflict.subject}\' (${clashConflict.time}, Room: ${clashConflict.room}) scheduled on this date and time.',
                                            style: const TextStyle(fontSize: 11, color: Color(0xFF991B1B), height: 1.3),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

                          // ─── 3. REASON FOR APPLICATION ────────────────────────────
                          const Text(
                            'REASON FOR APPLICATION *',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF64748B),
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _reasonController,
                            enabled: !isFormDisabled,
                            maxLines: 3,
                            style: const TextStyle(fontSize: 13),
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: isFormDisabled ? const Color(0xFFF8FAFC) : Colors.white,
                              hintText: isFormDisabled
                                  ? 'Form is disabled because this class session has already been approved for replacement.'
                                  : 'Enter reason for replacement (e.g. Attending faculty symposium, Medical leave, ...)',
                              hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                              errorText: reasonError,
                              errorStyle: const TextStyle(fontSize: 11, color: Color(0xFFDC2626)),
                              contentPadding: const EdgeInsets.all(12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: reasonError != null ? const Color(0xFFDC2626) : const Color(0xFFD4C9B4),
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: reasonError != null ? const Color(0xFFDC2626) : const Color(0xFFD4C9B4),
                                ),
                              ),
                              disabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),

                          // ─── 4. PROPOSED VENUE ────────────────────────────────────
                          const Text(
                            'PROPOSED VENUE *',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF64748B),
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _venueController,
                            enabled: !isFormDisabled,
                            style: const TextStyle(fontSize: 13),
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: isFormDisabled ? const Color(0xFFF8FAFC) : Colors.white,
                              hintText: isFormDisabled ? 'Form is disabled' : 'e.g. DK2, Lab H102',
                              hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                              errorText: venueError,
                              errorStyle: const TextStyle(fontSize: 11, color: Color(0xFFDC2626)),
                              prefixIcon: const Icon(Icons.room, size: 20, color: Color(0xFF64748B)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: venueError != null ? const Color(0xFFDC2626) : const Color(0xFFD4C9B4),
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: venueError != null ? const Color(0xFFDC2626) : const Color(0xFFD4C9B4),
                                ),
                              ),
                              disabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),

                          // ─── 5. SUPPORTING DOCUMENT ───────────────────────────────
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'SUPPORTING DOCUMENT *',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF64748B),
                                  fontFamily: 'monospace',
                                ),
                              ),
                              Text(
                                isFormDisabled
                                    ? '(Disabled)'
                                    : (_attachedFileName != null ? 'Attached' : '(Required: PDF, PNG, JPG)'),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: isFormDisabled
                                      ? const Color(0xFF94A3B8)
                                      : (_attachedFileName != null ? const Color(0xFF16A34A) : const Color(0xFFDC2626)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (_attachedFileName != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: isFormDisabled ? const Color(0xFFF1F5F9) : const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: isFormDisabled ? const Color(0xFFCBD5E1) : const Color(0xFF86EFAC)),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.check_circle_rounded,
                                    color: isFormDisabled ? const Color(0xFF94A3B8) : const Color(0xFF16A34A),
                                    size: 22,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _attachedFileName!,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: isFormDisabled ? const Color(0xFF64748B) : const Color(0xFF15803D),
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Document uploaded successfully',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: isFormDisabled ? const Color(0xFF64748B) : const Color(0xFF166534),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!isFormDisabled)
                                    IconButton(
                                      icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF64748B)),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(),
                                      tooltip: 'Remove document',
                                      onPressed: _isSubmitting
                                          ? null
                                          : () => setState(() {
                                                _attachedFileName = null;
                                                _attachedFileBase64 = null;
                                              }),
                                    ),
                                ],
                              ),
                            )
                          else ...[
                            OutlinedButton.icon(
                              onPressed: (isFormDisabled || _isSubmitting)
                                  ? null
                                  : () async {
                                      try {
                                        final file = await openFile(
                                          acceptedTypeGroups: const [
                                            XTypeGroup(
                                              label: 'Documents & Images',
                                              extensions: ['pdf', 'doc', 'docx', 'png', 'jpg', 'jpeg'],
                                            ),
                                          ],
                                        );
                                        if (file != null) {
                                          final bytes = await file.readAsBytes();
                                          final b64 = base64Encode(bytes);
                                          setState(() {
                                            _attachedFileName = file.name;
                                            _attachedFileBase64 = b64;
                                          });
                                        }
                                      } catch (e) {
                                        debugPrint('File picker error: $e');
                                      }
                                    },
                              icon: const Icon(Icons.upload_file_rounded, size: 18),
                              label: Text(
                                isFormDisabled
                                    ? 'Upload Supporting Document (Disabled)'
                                    : 'Upload Supporting Document (PDF / Image) *',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: isFormDisabled ? const Color(0xFF94A3B8) : const Color(0xFF0F1F3D),
                                side: BorderSide(color: isFormDisabled ? const Color(0xFFCBD5E1) : const Color(0xFFD4C9B4)),
                                backgroundColor: isFormDisabled ? const Color(0xFFF1F5F9) : null,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                alignment: Alignment.centerLeft,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isFormDisabled
                                  ? 'Application form is disabled for this approved class session.'
                                  : '* A supporting document (medical certificate, memo, or specification) is required.',
                              style: TextStyle(
                                fontSize: 11,
                                color: isFormDisabled ? const Color(0xFF64748B) : const Color(0xFFDC2626),
                                fontStyle: isFormDisabled ? FontStyle.italic : FontStyle.normal,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ─── 6. ADMIN NOTICE ──────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Icon(Icons.info_outline_rounded, size: 15, color: Color(0xFF64748B)),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'This replacement application will be reviewed and processed by the administrator.',
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ─── 7. BOTTOM ACTION BUTTONS ─────────────────────────────
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0F1F3D),
                            side: const BorderSide(color: Color(0xFFD4C9B4)),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: isFormValid && !_isSubmitting ? _handleSubmit : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: widget.theme.primary,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: const Color(0xFFE2E8F0),
                            disabledForegroundColor: const Color(0xFF94A3B8),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: _isSubmitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Text(
                                  'Submit Application',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  }
}
