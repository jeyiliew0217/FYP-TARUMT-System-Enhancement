import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/attendance_models.dart';
import 'package:tarumt_portal_1/models/timetable_slot.dart';
import 'package:tarumt_portal_1/models/replacement_application.dart';
import 'package:tarumt_portal_1/utils/academic_calendar.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/timetable_export_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';

class StaffAttendanceScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;

  const StaffAttendanceScreen({
    super.key,
    required this.user,
    required this.theme,
  });

  @override
  State<StaffAttendanceScreen> createState() => _StaffAttendanceScreenState();
}

class _StaffAttendanceScreenState extends State<StaffAttendanceScreen> {
  String _view = 'sessions'; // 'sessions' or 'detail'
  String _tab = 'today'; // 'today' or 'overall'
  String? _selectedCourseCode;
  List<Map<String, dynamic>> _staffOverallCourses = [];
  bool _isLoadingOverall = false;
  TeachingSession? _selectedSession;
  final List<StudentAttendanceRecord> _students = [];
  String? _generatedCode;
  bool _isGenerating = false;
  int _remainingSeconds = 0;
  Timer? _countdownTimer;
  int _roundNumber = 1;
  bool _isCodeExpired = false;
  List<Map<String, dynamic>> _sessionCodes = [];
  final Map<String, Map<String, dynamic>> _sessionActiveCodeCache = {};
  List<TimetableSlot> _staffSlots = [];
  bool _isLoadingSlots = true;
  String _studentSearchQuery = '';
  final TextEditingController _studentSearchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchStaffSlots();
    _fetchStaffOverallSummary();
  }

  Future<void> _fetchStaffSlots() async {
    setState(() => _isLoadingSlots = true);
    try {
      final now = DateTime.now();
      final todayDay = DateFormat('EEEE').format(now);
      final todayIsoDate = DateFormat('yyyy-MM-dd').format(now);
      final currentWeek = getCurrentSemesterWeek(now);

      // The Today tab strictly fetches only the classes scheduled for today
      final apiSlots = await ApiService.getStaffTimetable(
        staffId: widget.user.id,
        day: todayDay,
      );

      // Fetch replacement requests for this staff
      List<dynamic> repRaw = [];
      try {
        repRaw = await ApiService.getReplacementRequests(userId: widget.user.id);
      } catch (e) {
        debugPrint('Warning fetching staff replacements for attendance: $e');
      }

      final approvedReps = repRaw
          .map((r) => ReplacementApplication.fromJson(r as Map<String, dynamic>))
          .where((r) => r.status.trim().toLowerCase() == 'approved')
          .toList();

      var slots = apiSlots
          .map((s) => TimetableSlot.fromJson(s as Map<String, dynamic>))
          .where((slot) => slot.day == null || slot.day!.isEmpty || slot.day!.toLowerCase() == todayDay.toLowerCase())
          .toList();

      // 1. Filter OUT original slots that have been replaced today
      slots = slots.where((slot) {
        final isReplacedToday = approvedReps.any((rep) {
          final repWeek = rep.weekNumber;
          final origDateMatches = rep.origDate == todayIsoDate ||
              rep.origDate.toLowerCase().contains(todayDay.toLowerCase()) ||
              (rep.origWeek != null && rep.origWeek!.contains('Week $currentWeek') && rep.origDate.contains(todayIsoDate));
          final timeMatches = rep.origTime.trim() == slot.time.trim();
          final slotMatches = (rep.slotId != null && rep.slotId == slot.slotId);
          final subjectMatches = rep.course.toLowerCase().contains(slot.subject.toLowerCase().split(' ').first);

          return (slotMatches || (subjectMatches && timeMatches)) &&
              (repWeek == currentWeek || origDateMatches);
        });
        return !isReplacedToday;
      }).toList();

      // 2. Add approved replacement sessions that are taking place TODAY
      for (final rep in approvedReps) {
        if (rep.replacementDate == todayIsoDate) {
          final repType = (rep.classType.isNotEmpty && rep.classType != 'Class' && rep.classType != 'Replacement Class')
              ? rep.classType
              : 'Lecture';
          slots.add(TimetableSlot(
            slotId: rep.slotId ?? rep.id,
            day: todayDay,
            time: rep.replacementTime,
            subject: rep.course,
            room: rep.venue,
            lecturer: rep.staffName ?? widget.user.name,
            type: repType,
            color: const Color(0xFFD97706),
            classGroup: rep.group,
            isReplacement: true,
          ));
        }
      }

      if (mounted) {
        setState(() {
          _staffSlots = slots;
          _isLoadingSlots = false;
        });
        // Eagerly prefetch active codes for all today's sessions so they appear instantly on tap
        for (final s in slots) {
          if (s.slotId != null && s.slotId!.isNotEmpty) {
            _preloadActiveCode(s.slotId!);
          }
        }
        return;
      }
    } catch (e) {
      debugPrint('Error fetching staff slots from DB: $e');
    }

    if (mounted) {
      setState(() {
        _staffSlots = [];
        _isLoadingSlots = false;
      });
    }
  }

  Future<void> _fetchStaffOverallSummary() async {
    setState(() => _isLoadingOverall = true);
    try {
      final data = await ApiService.getStaffAttendanceSummary(
        staffId: widget.user.id,
      );
      if (mounted) {
        setState(() {
          _staffOverallCourses = List<Map<String, dynamic>>.from(data);
          _isLoadingOverall = false;
        });
        return;
      }
    } catch (e) {
      debugPrint('Error fetching staff overall summary: $e');
    }

    if (mounted) {
      setState(() {
        _staffOverallCourses = [];
        _isLoadingOverall = false;
      });
    }
  }

  Future<void> _fetchSessionStudents(String slotId) async {
    try {
      final res = await ApiService.getSessionAttendanceList(slotId: slotId);
      final rawStudents = res['data'] as List<dynamic>? ?? [];
      if (rawStudents.isNotEmpty && mounted) {
        setState(() {
          _students.clear();
          _selectedStudentIds.clear();
          for (final st in rawStudents) {
            final hasRec = st['record_id'] != null ||
                (st['has_record'] != null &&
                    (st['has_record'] == 1 || st['has_record'] == '1'));
            _students.add(StudentAttendanceRecord(
              id: st['student_id']?.toString() ?? '',
              name: st['student_name']?.toString() ?? '',
              group: st['class_group']?.toString() ?? '',
              status: st['status']?.toString() ?? '',
              registeredTime: st['marked_time']?.toString() ?? '—',
              remark: st['remark']?.toString() ?? '',
              hasRecord: hasRec,
            ));
          }
        });
      }
    } catch (e) {
      debugPrint('Error fetching session students: $e');
    }
  }

  // Edit status modal state
  StudentAttendanceRecord? _editingStudent;
  String _editStatus = 'Present';
  final TextEditingController _editRemarkController = TextEditingController();
  Set<String> _selectedStudentIds = {};

  static const Map<String, Color> kTypeColors = {
    'Practical': Color(0xFF166534),
    'Lecture': Color(0xFF1D4ED8),
    'Tutorial': Color(0xFF7C3AED),
    'Lab': Color(0xFFC8860A),
  };

  static const Map<String, Map<String, dynamic>> kStatusStyles = {
    'Present': {
      'bg': Color(0xFFDCFCE7),
      'text': Color(0xFF166534),
      'border': Color(0xFF86EFAC),
    },
    'Absent': {
      'bg': Color(0xFFFEE2E2),
      'text': Color(0xFF991B1B),
      'border': Color(0xFFFCA5A5),
    },
    'Leave': {
      'bg': Color(0xFFFFF7ED),
      'text': Color(0xFFEA580C),
      'border': Color(0xFFFED7AA),
    },
    'Late': {
      'bg': Color(0xFFFEF3C7),
      'text': Color(0xFF92400E),
      'border': Color(0xFFFDE68A),
    },
  };

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _editRemarkController.dispose();
    _studentSearchController.dispose();
    super.dispose();
  }

  static (int, int)? _parseStartAndEndMinutes(String timeSlot) {
    try {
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
      int endMin = parsePart(parts[1]);
      if (endMin <= startMin) {
        // Range crosses midnight, e.g. 10PM-12AM (1320 -> 1440), 11PM-1AM
        endMin += 24 * 60;
      }
      return (startMin, endMin);
    } catch (_) {
      return null;
    }
  }

  bool _isDuringClass(String timeSlot) {
    final times = _parseStartAndEndMinutes(timeSlot);
    if (times == null) return true;
    final (startMin, endMin) = times;
    final now = DateTime.now();
    int nowMin = now.hour * 60 + now.minute;
    if (endMin >= 1440 && nowMin < startMin) {
      nowMin += 1440;
    }
    return nowMin >= startMin && nowMin <= endMin;
  }

  bool _isClassOver(String timeSlot) {
    final times = _parseStartAndEndMinutes(timeSlot);
    if (times == null) return false;
    final (startMin, endMin) = times;
    final now = DateTime.now();
    int nowMin = now.hour * 60 + now.minute;
    if (endMin >= 1440 && nowMin < startMin) {
      nowMin += 1440;
    }
    return nowMin > endMin;
  }

  int _getClassStatusRank(String timeSlot) {
    final times = _parseStartAndEndMinutes(timeSlot);
    if (times == null) return 1;
    final (startMin, endMin) = times;
    final now = DateTime.now();
    int nowMin = now.hour * 60 + now.minute;
    if (endMin >= 1440 && nowMin < startMin) {
      nowMin += 1440;
    }

    if (nowMin >= startMin && nowMin <= endMin) {
      return 0; // Ongoing (Top)
    } else if (nowMin < startMin) {
      return 1; // Upcoming
    } else {
      return 2; // Over (Last queue)
    }
  }

  void _startCountdown(int seconds) {
    _countdownTimer?.cancel();
    setState(() {
      _remainingSeconds = seconds;
      _isCodeExpired = seconds <= 0;
    });

    if (seconds > 0) {
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (_remainingSeconds > 1) {
          setState(() {
            _remainingSeconds--;
          });
          if (_remainingSeconds % 5 == 0 && _selectedSession != null) {
            _fetchSessionStudents(_selectedSession!.id);
          }
        } else {
          timer.cancel();
          setState(() {
            _remainingSeconds = 0;
            _isCodeExpired = true;
            if (_generatedCode != null) {
              final exists = _sessionCodes.any((c) => c['code'] == _generatedCode);
              if (exists) {
                final idx = _sessionCodes.indexWhere((c) => c['code'] == _generatedCode);
                _sessionCodes[idx]['is_expired'] = true;
              } else {
                _sessionCodes.add({
                  'code': _generatedCode!,
                  'round_number': _roundNumber,
                  'is_expired': true,
                });
              }
              _generatedCode = null;
            }
          });
          if (_selectedSession != null) {
            _fetchSessionStudents(_selectedSession!.id);
          }
        }
      });
    }
  }

  String _formatTimerString(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _preloadActiveCode(String slotId) async {
    try {
      final res = await ApiService.getActiveAttendanceCode(slotId: slotId);
      _sessionActiveCodeCache[slotId] = res;
    } catch (_) {}
  }

  Future<void> _checkActiveSessionCode(String slotId) async {
    try {
      final res = await ApiService.getActiveAttendanceCode(slotId: slotId);
      _sessionActiveCodeCache[slotId] = res;
      if (!mounted) return;

      final rawCodes = res['all_codes'] as List<dynamic>? ?? [];
      final parsedCodes = rawCodes.map((c) => Map<String, dynamic>.from(c as Map)).toList();

      if (res['has_active_code'] == true && res['data'] != null) {
        final data = res['data'] as Map<String, dynamic>;
        final code = data['attendance_code']?.toString();
        final remSec = int.tryParse(data['remaining_seconds']?.toString() ?? '0') ?? 0;
        final round = int.tryParse(res['round_number']?.toString() ?? '1') ?? 1;
        setState(() {
          _generatedCode = code;
          _roundNumber = round;
          _isCodeExpired = remSec <= 0;
          _sessionCodes = parsedCodes;
        });
        _startCountdown(remSec);
      } else if (res['code_expired'] == true) {
        final round = int.tryParse(res['round_number']?.toString() ?? '1') ?? 1;
        setState(() {
          _generatedCode = null;
          _roundNumber = round;
          _isCodeExpired = true;
          _remainingSeconds = 0;
          _sessionCodes = parsedCodes;
        });
      } else {
        setState(() {
          _generatedCode = null;
          _remainingSeconds = 0;
          _isCodeExpired = false;
          _sessionCodes = parsedCodes;
        });
      }
    } catch (e) {
      debugPrint('Error checking active code: $e');
    }
  }

  Future<void> _generateCode() async {
    setState(() {
      _isGenerating = true;
    });

    try {
      final slotId = _selectedSession?.id ?? 'SLOT001';
      final res = await ApiService.generateAttendanceCode(
        slotId: slotId,
        staffUserId: widget.user.id,
      );

      if (mounted) {
        if (res['status'] == 'success') {
          final code = res['attendance_code']?.toString();
          final durationSec = int.tryParse(res['valid_duration_seconds']?.toString() ?? '900') ?? 900;
          final round = int.tryParse(res['round_number']?.toString() ?? '1') ?? (_roundNumber + 1);
          final rawCodes = res['all_codes'] as List<dynamic>? ?? [];
          final parsedCodes = rawCodes.map((c) => Map<String, dynamic>.from(c as Map)).toList();

          setState(() {
            _generatedCode = code;
            _roundNumber = round;
            _isGenerating = false;
            _isCodeExpired = false;
            if (parsedCodes.isNotEmpty) {
              _sessionCodes = parsedCodes;
            } else if (code != null) {
              _sessionCodes.add({
                'code': code,
                'round_number': round,
                'is_expired': false,
              });
            }
          });
          _startCountdown(durationSec);
          _fetchSessionStudents(slotId);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF166534),
              content: Text('Attendance Code generated and active for 15 minutes!'),
            ),
          );
        } else {
          final existingCode = res['current_code']?.toString();
          final remSec = int.tryParse(res['remaining_seconds']?.toString() ?? '0') ?? 0;
          setState(() {
            _generatedCode = existingCode ?? _generatedCode;
            _isGenerating = false;
          });
          if (remSec > 0) {
            _startCountdown(remSec);
          }
          if (res['message'] != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: const Color(0xFFD97706),
                content: Text(res['message'].toString()),
              ),
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        final rand = Random();
        final code = (100000 + rand.nextInt(900000)).toString();
        setState(() {
          _generatedCode = code;
          _isGenerating = false;
          _isCodeExpired = false;
          _sessionCodes.add({
            'code': code,
            'round_number': _roundNumber,
            'is_expired': false,
          });
        });
        _startCountdown(900);
      }
    }
  }

  void _openEditModal(StudentAttendanceRecord st) {
    setState(() {
      _editingStudent = st;
      // If student status is Leave, keep Leave (shows in orange); otherwise staff can change between Present or Absent
      _editStatus = st.status == 'Leave'
          ? 'Leave'
          : (st.status == 'Absent' ? 'Absent' : 'Present');
      _editRemarkController.text = st.remark;
    });
    _showEditStudentDialog();
  }

  Future<void> _saveEditModal() async {
    if (_editingStudent == null || _selectedSession == null) return;
    final studentId = _editingStudent!.id;
    final isStudentOnLeave = _editingStudent!.status == 'Leave';

    // If the student attendance status is Leave, staff cannot change to present or absent
    if (isStudentOnLeave && (_editStatus == 'Present' || _editStatus == 'Absent')) {
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot change attendance: Student is on approved Leave.'),
          backgroundColor: Color(0xFFEA580C),
        ),
      );
      return;
    }

    final newStatus = isStudentOnLeave ? 'Leave' : _editStatus;
    final newRemark = _editRemarkController.text.trim();
    final slotId = _selectedSession!.id;

    setState(() {
      final index = _students.indexWhere((s) => s.id == studentId);
      if (index != -1) {
        _students[index] = StudentAttendanceRecord(
          id: _editingStudent!.id,
          name: _editingStudent!.name,
          group: _editingStudent!.group,
          status: newStatus,
          registeredTime: newStatus == 'Absent'
              ? '—'
              : (_editingStudent!.registeredTime.isNotEmpty
                  ? _editingStudent!.registeredTime
                  : DateFormat('dd/MM/yyyy, h:mm a').format(DateTime.now())),
          remark: newRemark,
          hasRecord: true,
        );
      }
      _editingStudent = null;
    });
    Navigator.of(context, rootNavigator: true).pop();

    try {
      final res = await ApiService.updateStudentAttendanceStatus(
        slotId: slotId,
        studentUserId: studentId,
        status: newStatus,
        remark: newRemark,
      );
      if (res['status'] == 'success' && res['marked_time'] != null && mounted) {
        setState(() {
          final idx = _students.indexWhere((s) => s.id == studentId);
          if (idx != -1) {
            _students[idx] = StudentAttendanceRecord(
              id: _students[idx].id,
              name: _students[idx].name,
              group: _students[idx].group,
              status: _students[idx].status,
              registeredTime: res['marked_time'].toString(),
              remark: _students[idx].remark,
              hasRecord: true,
            );
          }
        });
      }
    } catch (e) {
      debugPrint('Error saving student attendance status: $e');
    }
  }

  /// Mark multiple selected students as Present or Absent (Leave status students cannot be changed)
  Future<void> _markSelected(String status, {String? remark}) async {
    if (_selectedSession == null || _selectedStudentIds.isEmpty) return;
    final slotId = _selectedSession!.id;
    final targetIds = Set<String>.from(_selectedStudentIds);

    // Exclude students who already have an approved Leave from Admin
    final eligibleStudents = _students
        .where((s) => targetIds.contains(s.id) && s.status != 'Leave')
        .toList();
    final eligibleIds = eligibleStudents.map((s) => s.id).toList();
    final leaveCount = targetIds.length - eligibleIds.length;

    if (eligibleIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFEA580C),
          content: Text('Selected student(s) have approved Leave and cannot be changed to Present or Absent.'),
          duration: Duration(seconds: 3),
        ),
      );
      setState(() => _selectedStudentIds.clear());
      return;
    }

    final finalRemark = remark != null && remark.isNotEmpty
        ? remark
        : (status == 'Absent' ? 'Marked Absent by staff' : '');

    setState(() {
      for (int i = 0; i < _students.length; i++) {
        final st = _students[i];
        // Leave is approved by Admin; do not overwrite approved Leave
        if (st.status == 'Leave') continue;

        if (targetIds.contains(st.id)) {
          _students[i] = StudentAttendanceRecord(
            id: st.id,
            name: st.name,
            group: st.group,
            status: status,
            registeredTime: status == 'Absent'
                ? '—'
                : DateFormat('dd/MM/yyyy, h:mm a').format(DateTime.now()),
            remark: finalRemark.isNotEmpty ? finalRemark : st.remark,
            hasRecord: true,
          );
        }
      }
      _selectedStudentIds.clear();
    });

    final String msg = leaveCount > 0
        ? 'Marked ${eligibleIds.length} student(s) as $status. ($leaveCount on approved Leave were unchanged).'
        : 'Marked ${eligibleIds.length} student(s) as $status.';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: status == 'Present' ? const Color(0xFF166534) : const Color(0xFF991B1B),
        content: Text(msg),
        duration: const Duration(seconds: 3),
      ),
    );

    try {
      await ApiService.batchUpdateAttendanceStatus(
        slotId: slotId,
        studentUserIds: eligibleIds,
        status: status,
        remark: finalRemark,
      );
    } catch (e) {
      debugPrint('Error batch updating selected attendance: $e');
    }
  }

  /// Show popup dialog to allow staff to enter remark when marking selected students as Absent
  Future<void> _showMarkSelectedAbsentDialog() async {
    if (_selectedSession == null || _selectedStudentIds.isEmpty) return;

    final targetIds = Set<String>.from(_selectedStudentIds);
    final eligibleStudents = _students
        .where((s) => targetIds.contains(s.id) && s.status != 'Leave')
        .toList();
    final leaveCount = targetIds.length - eligibleStudents.length;

    if (eligibleStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFEA580C),
          content: Text('Selected student(s) have approved Leave and cannot be changed to Absent.'),
          duration: Duration(seconds: 3),
        ),
      );
      setState(() => _selectedStudentIds.clear());
      return;
    }

    final remarkController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFD4C9B4)),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.cancel_rounded, size: 20, color: Color(0xFF991B1B)),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Mark Selected as Absent',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F1F3D),
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You are marking ${eligibleStudents.length} selected student(s) as Absent.',
                  style: const TextStyle(
                    fontSize: 14,
                    color: Color(0xFF334155),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (leaveCount > 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFED7AA)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline, size: 16, color: Color(0xFFEA580C)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$leaveCount student(s) with approved Leave will be kept unchanged.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFFC2410C),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                const Text(
                  'REMARK (OPTIONAL)',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    fontFamily: 'monospace',
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: remarkController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: 'e.g. Unexcused absence, Did not attend class, Medical reason',
                    hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                    filled: true,
                    fillColor: const Color(0xFFFAF8F5),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFD4C9B4)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFD4C9B4)),
                    ),
                    focusedBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                      borderSide: BorderSide(color: Color(0xFF991B1B), width: 1.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF991B1B),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm Absent'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await _markSelected('Absent', remark: remarkController.text.trim());
    }
  }

  Future<void> _markAll(String status) async {
    if (_selectedSession == null || _students.isEmpty) return;
    final slotId = _selectedSession!.id;
    // Exclude students who already have an approved Leave from Admin
    final studentIds = _students
        .where((s) => s.status != 'Leave')
        .map((s) => s.id)
        .toList();

    setState(() {
      for (int i = 0; i < _students.length; i++) {
        final st = _students[i];
        // Leave is approved by Admin; Mark All should not overwrite approved Leave
        if (st.status == 'Leave') continue;
        _students[i] = StudentAttendanceRecord(
          id: st.id,
          name: st.name,
          group: st.group,
          status: status,
          registeredTime: status == 'Absent'
              ? '—'
              : DateFormat('dd/MM/yyyy, h:mm a').format(DateTime.now()),
          remark: st.remark,
          hasRecord: true,
        );
      }
      _selectedStudentIds.clear();
    });

    try {
      await ApiService.batchUpdateAttendanceStatus(
        slotId: slotId,
        studentUserIds: studentIds,
        status: status,
      );
    } catch (e) {
      debugPrint('Error batch updating attendance: $e');
    }
  }

  void _showEditStudentDialog() {
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final st = _editingStudent;
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFD4C9B4)),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Student Details',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F1F3D),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    st?.name ?? '',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 380,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Student Details Information Card
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF8F5),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                const SizedBox(
                                  width: 120,
                                  child: Text(
                                    'Student ID:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                                Text(
                                  st?.id ?? '—',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    fontFamily: 'monospace',
                                    color: Color(0xFF0F1F3D),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const SizedBox(
                                  width: 120,
                                  child: Text(
                                    'Class Group:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                                Text(
                                  st?.group ?? '—',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    fontFamily: 'monospace',
                                    color: Color(0xFF0F1F3D),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const SizedBox(
                                  width: 120,
                                  child: Text(
                                    'Registered Time:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                                Text(
                                  (st?.registeredTime ?? '').isEmpty ? '—' : st!.registeredTime,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'STATUS',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF64748B),
                          fontFamily: 'monospace',
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: ['Present', 'Absent', 'Leave'].map((s) {
                          final isSelected = _editStatus == s;
                          final isLeave = s == 'Leave';
                          final bool isLeaveApproved = st?.status == 'Leave';

                          if (isLeave) {
                            // Staff cannot click the Leave button.
                            // The Leave button will remain there, but only will show in orange when the leave application
                            // for the specific student is approved by admin.
                            final bool showOrange = isLeaveApproved && isSelected;
                            final Color bg = showOrange ? const Color(0xFFFFF7ED) : const Color(0xFFF8FAFC);
                            final Color text = showOrange ? const Color(0xFFEA580C) : const Color(0xFF94A3B8);
                            final Color border = showOrange ? const Color(0xFFFED7AA) : const Color(0xFFE2E8F0);

                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Tooltip(
                                  message: isLeaveApproved
                                      ? 'Leave approved by Admin'
                                      : 'Leave status is granted only when approved by Admin',
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: bg,
                                      foregroundColor: text,
                                      side: BorderSide(
                                        color: border,
                                        width: showOrange ? 2 : 1,
                                      ),
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    onPressed: null, // Staff cannot click the Leave button
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (showOrange) ...[
                                          const Icon(Icons.check_circle_rounded, size: 14, color: Color(0xFFEA580C)),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          'Leave',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: text,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }

                          // Present and Absent: If student status is Leave, staff cannot change to present or absent
                          final style = kStatusStyles[s]!;
                          final bool isPresentOrAbsentDisabled = isLeaveApproved;

                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Tooltip(
                                message: isPresentOrAbsentDisabled
                                    ? 'Cannot change to $s: Student is on approved Leave'
                                    : '',
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: isPresentOrAbsentDisabled
                                        ? const Color(0xFFF1F5F9)
                                        : (isSelected ? style['bg'] : Colors.white),
                                    foregroundColor: isPresentOrAbsentDisabled
                                        ? const Color(0xFF94A3B8)
                                        : (isSelected ? style['text'] : const Color(0xFF64748B)),
                                    side: BorderSide(
                                      color: isPresentOrAbsentDisabled
                                          ? const Color(0xFFE2E8F0)
                                          : (isSelected ? style['border'] : const Color(0xFFD4C9B4)),
                                      width: isSelected ? 2 : 1,
                                    ),
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: isPresentOrAbsentDisabled
                                      ? null
                                      : () {
                                          setDialogState(() => _editStatus = s);
                                          setState(() => _editStatus = s);
                                        },
                                  child: Text(
                                    s,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: isPresentOrAbsentDisabled ? const Color(0xFF94A3B8) : null,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      if (st?.status == 'Leave') ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFED7AA)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.lock_rounded, size: 16, color: Color(0xFFEA580C)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  st?.remark.isNotEmpty == true
                                      ? 'Admin Approved Leave: ${st!.remark}. Status is locked and cannot be changed to Present or Absent.'
                                      : 'Leave application approved by admin. Status is locked and cannot be changed to Present or Absent.',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFFC2410C),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 6),
                        const Text(
                          'Note: Staff can change status to Present or Absent. Leave status is granted only when approved by Admin.',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF94A3B8),
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      const Text(
                        'REMARKS',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF64748B),
                          fontFamily: 'monospace',
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _editRemarkController,
                        decoration: InputDecoration(
                          hintText: 'e.g. Sick leave, Medical certificate, Personal reason',
                          hintStyle: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF94A3B8),
                          ),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(color: Color(0xFFD4C9B4)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(color: Color(0xFFD4C9B4)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: widget.theme.primary, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
                  child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.theme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: _saveEditModal,
                  child: const Text('Save Changes'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingSlots) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_view == 'sessions') {
      return _buildSessionsView();
    }
    return _buildDetailView();
  }

  Widget _buildSessionsView() {
    final todayDay = DateFormat('EEEE').format(DateTime.now());
    final todayDateStr = '${todayDay.substring(0, 3)} - ${DateFormat('dd/MM/yyyy').format(DateTime.now())}';
    final sessions = _staffSlots.map((slot) {
      final codeParts = slot.subject.split(' ');
      final courseCode = codeParts.isNotEmpty ? codeParts[0] : 'CS201';
      return TeachingSession(
        id: slot.slotId ?? '${slot.subject}-${slot.time}-${slot.classGroup}',
        subject: slot.subject,
        code: courseCode,
        type: slot.type,
        group: slot.classGroup ?? 'RSW2G1',
        room: slot.room,
        time: slot.time,
        date: todayDateStr,
        totalStudents: slot.enrolledStudentsCount ?? (_students.isNotEmpty ? _students.length : 35),
        isReplacement: slot.isReplacement,
      );
    }).toList();

    // Ongoing classes always show on top (rank 0), upcoming in middle (rank 1), ended/over auto move to last queue (rank 2)
    sessions.sort((a, b) {
      final rankA = _getClassStatusRank(a.time);
      final rankB = _getClassStatusRank(b.time);
      if (rankA != rankB) return rankA.compareTo(rankB);

      final timesA = _parseStartAndEndMinutes(a.time);
      final timesB = _parseStartAndEndMinutes(b.time);
      final startA = timesA?.$1 ?? 0;
      final startB = timesB?.$1 ?? 0;
      return startA.compareTo(startB);
    });

    return RefreshIndicator(
      onRefresh: () async {
        await _fetchStaffSlots();
        await _fetchStaffOverallSummary();
        if (_selectedSession != null) {
          await _fetchSessionStudents(_selectedSession!.id);
        }
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'STAFF PORTAL — DATA STRUCTURES LECTURER & TUTOR',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF94A3B8),
                  letterSpacing: 1.2,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Attendance\nManagement',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F1F3D),
                  letterSpacing: -0.5,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _tab == 'today'
                    ? 'Select a class session scheduled for today to manage student attendance, generate registration codes, or update attendance records.'
                    : 'Review overall student attendance rates and performance across all courses you teach this semester.',
                style: const TextStyle(fontSize: 14, color: Color(0xFF64748B), height: 1.6),
              ),
              const SizedBox(height: 20),

              // Tab Switcher (Row with two columns)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDE6D6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildTabButton(id: 'today', label: 'Today'),
                    ),
                    Expanded(
                      child: _buildTabButton(id: 'overall', label: 'Overall'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              if (_tab == 'today') ...[
                if (sessions.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(36),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFD4C9B4)),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'No sessions scheduled for today',
                    style: TextStyle(
                      fontSize: 18,
                      color: Color(0xFF94A3B8),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else
                ...sessions.map((sess) {
                  final isOngoing = _isDuringClass(sess.time);
                  final isOver = _isClassOver(sess.time);
                  final typeColor = kTypeColors[sess.type] ?? const Color(0xFF64748B);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    child: InkWell(
                      onTap: () {
                        final cached = _sessionActiveCodeCache[sess.id];
                        setState(() {
                          _selectedSession = sess;
                          _view = 'detail';
                          if (cached != null) {
                            final rawCodes = cached['all_codes'] as List<dynamic>? ?? [];
                            final parsedCodes = rawCodes.map((c) => Map<String, dynamic>.from(c as Map)).toList();
                            _sessionCodes = parsedCodes;

                            if (cached['has_active_code'] == true && cached['data'] != null) {
                              final data = cached['data'] as Map<String, dynamic>;
                              final code = data['attendance_code']?.toString();
                              final remSec = int.tryParse(data['remaining_seconds']?.toString() ?? '0') ?? 0;
                              final round = int.tryParse(cached['round_number']?.toString() ?? '1') ?? 1;
                              _generatedCode = code;
                              _roundNumber = round;
                              _isCodeExpired = remSec <= 0;
                              _remainingSeconds = remSec;
                              if (remSec > 0) {
                                _startCountdown(remSec);
                              }
                            } else if (cached['code_expired'] == true) {
                              final round = int.tryParse(cached['round_number']?.toString() ?? '1') ?? 1;
                              _generatedCode = null;
                              _roundNumber = round;
                              _isCodeExpired = true;
                              _remainingSeconds = 0;
                            } else {
                              _generatedCode = null;
                              _remainingSeconds = 0;
                              _isCodeExpired = false;
                            }
                          } else {
                            _generatedCode = null;
                            _isCodeExpired = false;
                            _remainingSeconds = 0;
                          }
                        });
                        _fetchSessionStudents(sess.id);
                        _checkActiveSessionCode(sess.id);
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: isOver ? const Color(0xFFF1F5F9) : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isOver ? const Color(0xFFCBD5E1) : const Color(0xFFD4C9B4),
                            width: isOngoing ? 1.5 : 1,
                          ),
                          boxShadow: isOver
                              ? null
                              : const [
                                  BoxShadow(
                                    color: Color(0x0A0F1F3D),
                                    blurRadius: 16,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isOver ? const Color(0xFF94A3B8) : typeColor,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        sess.type,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (sess.isReplacement) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFFF59E0B)),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.swap_horiz_rounded, size: 13, color: Color(0xFFB45309)),
                                            SizedBox(width: 4),
                                            Text(
                                              'Replacement',
                                              style: TextStyle(
                                                color: Color(0xFFB45309),
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                    if (isOngoing) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFDCFCE7),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFF86EFAC)),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.circle, size: 8, color: Color(0xFF166534)),
                                            SizedBox(width: 4),
                                            Text(
                                              'ONGOING',
                                              style: TextStyle(
                                                color: Color(0xFF166534),
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ] else if (isOver) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE2E8F0),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFFCBD5E1)),
                                        ),
                                        child: const Text(
                                          'ENDED',
                                          style: TextStyle(
                                            color: Color(0xFF64748B),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  sess.group,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isOver ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '${sess.subject} (${sess.code})',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                color: isOver ? const Color(0xFF64748B) : const Color(0xFF0F1F3D),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '📅 Date: ${sess.date}',
                              style: TextStyle(
                                fontSize: 13,
                                color: isOver ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '🕒 Time: ${TimetableExportService.formatClassTimeRange(sess.time)}',
                              style: TextStyle(
                                fontSize: 13,
                                color: isOver ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '📍 Venue: ${sess.room}',
                              style: TextStyle(
                                fontSize: 13,
                                color: isOver ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Divider(
                              color: isOver ? const Color(0xFFE2E8F0) : const Color(0xFFF0EBE1),
                              height: 1,
                            ),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Roster: ${sess.totalStudents} Students',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF94A3B8),
                                  ),
                                ),
                                Text(
                                  isOver ? 'View Records →' : 'Enter Management →',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: isOver ? const Color(0xFF64748B) : widget.theme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ] else ...[
                _buildOverallCoursesView(),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

  Widget _buildTabButton({required String id, required String label}) {
    final isSelected = _tab == id;
    return GestureDetector(
      onTap: () {
        setState(() {
          _tab = id;
          _selectedCourseCode = null;
        });
        if (id == 'overall') {
          _fetchStaffOverallSummary();
        } else {
          _fetchStaffSlots();
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? widget.theme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: isSelected ? const Color(0xFFF5F0E8) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }

  Widget _buildOverallCoursesView() {
    if (_isLoadingOverall) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_selectedCourseCode != null) {
      final selectedCourse = _staffOverallCourses.firstWhere(
        (c) => c['code'] == _selectedCourseCode,
        orElse: () => {},
      );

      if (selectedCourse.isNotEmpty) {
        return _buildCourseDrillDownView(selectedCourse);
      }
    }

    if (_staffOverallCourses.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(36),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFD4C9B4)),
        ),
        alignment: Alignment.center,
        child: const Text(
          'No courses found for this semester',
          style: TextStyle(
            fontSize: 16,
            color: Color(0xFF94A3B8),
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _staffOverallCourses.map((c) {
        final pct = int.tryParse(c['percentage']?.toString() ?? '0') ?? 0;
        final isSafe = pct >= 80;
        final chartColor = isSafe ? const Color(0xFF166534) : const Color(0xFFDC2626);
        final statusBg = isSafe ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2);
        final statusText = isSafe ? 'Safe' : 'At Risk';
        final totalStudents = c['total_students'] ?? 0;
        final classesPassed = c['classes_passed'] ?? 0;

        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          child: InkWell(
            onTap: () {
              setState(() {
                _selectedCourseCode = c['code']?.toString();
              });
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFD4C9B4)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0A0F1F3D),
                    blurRadius: 16,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c['code']?.toString() ?? '',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF94A3B8),
                            fontFamily: 'monospace',
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          c['course']?.toString() ?? '',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: statusBg,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                statusText,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: chartColor,
                                ),
                              ),
                            ),
                            Text(
                              '$totalStudents Enrolled',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const Text(
                              '·',
                              style: TextStyle(color: Color(0xFF94A3B8)),
                            ),
                            Text(
                              '$classesPassed Classes Passed',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildMiniStaffStatChip(
                        icon: Icons.check_circle_rounded,
                        iconColor: const Color(0xFF16A34A),
                        bgColor: const Color(0xFFDCFCE7),
                        textColor: const Color(0xFF166534),
                        count: int.tryParse(c['total_present']?.toString() ?? c['total_attended']?.toString() ?? '0') ?? 0,
                        label: 'Present',
                      ),
                      const SizedBox(width: 4),
                      _buildMiniStaffStatChip(
                        icon: Icons.cancel_rounded,
                        iconColor: const Color(0xFFDC2626),
                        bgColor: const Color(0xFFFEE2E2),
                        textColor: const Color(0xFF991B1B),
                        count: int.tryParse(c['total_absent']?.toString() ?? '0') ?? 0,
                        label: 'Absent',
                      ),
                      const SizedBox(width: 4),
                      _buildMiniStaffStatChip(
                        icon: Icons.event_busy_rounded,
                        iconColor: const Color(0xFFEA580C),
                        bgColor: const Color(0xFFFFF7ED),
                        textColor: const Color(0xFFEA580C),
                        borderColor: const Color(0xFFFED7AA),
                        count: int.tryParse(c['total_leave']?.toString() ?? '0') ?? 0,
                        label: 'Leave',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  bool _isReplacementClassPassed(Map<String, dynamic> rep) {
    try {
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
          if (hm.length > 1) {
            minute = int.tryParse(hm[1].trim()) ?? 0;
          }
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
        return DateTime.now().isAfter(classEnd);
      }
    } catch (_) {}
    return false;
  }

  Widget _buildReplacementNoticeCard(Map<String, dynamic> rep, {bool isPassed = false}) {
    final reqId = rep['request_id']?.toString() ?? '';
    final repDate = rep['formatted_replacement_date']?.toString() ?? rep['replacement_date']?.toString() ?? '';
    final origDate = rep['formatted_original_date']?.toString() ?? rep['original_date']?.toString() ?? '';
    final repTime = rep['replacement_time']?.toString() ?? '';
    final venue = rep['venue']?.toString() ?? 'TBA';
    final reason = rep['reason']?.toString() ?? '';
    final weekNum = rep['week_number']?.toString() ?? '';
    final origTime = rep['original_time']?.toString() ?? '';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isPassed ? const Color(0xFFF8FAFC) : const Color(0xFFF5F7FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isPassed ? const Color(0xFFCBD5E1) : const Color(0xFF818CF8),
          width: isPassed ? 1 : 1.5,
        ),
        boxShadow: isPassed
            ? null
            : const [
                BoxShadow(
                  color: Color(0x084338CA),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isPassed ? const Color(0xFF64748B) : const Color(0xFF4338CA),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'REPLACEMENT CLASS',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (weekNum.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isPassed ? const Color(0xFFF1F5F9) : const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: isPassed ? const Color(0xFFCBD5E1) : const Color(0xFFC7D2FE)),
                  ),
                  child: Text(
                    'Week $weekNum',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isPassed ? const Color(0xFF475569) : const Color(0xFF3730A3),
                    ),
                  ),
                ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isPassed ? const Color(0xFFF1F5F9) : const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: isPassed ? const Color(0xFFCBD5E1) : const Color(0xFF86EFAC)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isPassed ? Icons.check_circle_outline_rounded : Icons.check_circle_rounded,
                      size: 13,
                      color: isPassed ? const Color(0xFF64748B) : const Color(0xFF166534),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isPassed ? 'Passed' : 'Approved',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isPassed ? const Color(0xFF64748B) : const Color(0xFF166534),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.event_available_rounded,
                size: 18,
                color: isPassed ? const Color(0xFF64748B) : const Color(0xFF4338CA),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$repDate · $repTime',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isPassed ? const Color(0xFF475569) : const Color(0xFF0F1F3D),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 14, color: Color(0xFF64748B)),
                        const SizedBox(width: 4),
                        Text(
                          'Venue: $venue',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF475569),
                          ),
                        ),
                        if (reqId.isNotEmpty) ...[
                          const Text(' · ', style: TextStyle(color: Color(0xFF94A3B8))),
                          Text(
                            reqId,
                            style: const TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 13, color: Color(0xFF64748B)),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        'Replaces Original Session: $origDate${origTime.isNotEmpty ? " ($origTime)" : ""}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ],
                ),
                if (reason.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Reason: $reason',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCourseDrillDownView(Map<String, dynamic> c) {
    final pct = int.tryParse(c['percentage']?.toString() ?? '0') ?? 0;
    final isSafe = pct >= 80;
    final chartColor = isSafe ? const Color(0xFF166534) : const Color(0xFFDC2626);
    final statusBg = isSafe ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2);
    final statusText = isSafe ? 'Safe' : 'At Risk';
    final totalStudents = c['total_students'] ?? 0;
    final classesPassed = c['classes_passed'] ?? 0;
    final totalAttended = c['total_attended'] ?? 0;
    final studentsSafe = c['students_safe'] ?? 0;
    final studentsAtRisk = c['students_at_risk'] ?? 0;
    final students = (c['students'] as List<dynamic>? ?? []);
    final slots = (c['slots'] as List<dynamic>? ?? []);
    final replacementClasses = (c['replacement_classes'] as List<dynamic>? ?? []);
    final activeReplacements = replacementClasses.where((r) => !_isReplacementClassPassed(r)).toList();
    final passedReplacements = replacementClasses.where((r) => _isReplacementClassPassed(r)).toList();

    final filteredStudents = students.where((st) {
      if (_studentSearchQuery.isEmpty) return true;
      final q = _studentSearchQuery.toLowerCase();
      final name = (st['name']?.toString() ?? '').toLowerCase();
      final sid = (st['student_id']?.toString() ?? '').toLowerCase();
      return name.contains(q) || sid.contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Back to course overview button
        TextButton.icon(
          onPressed: () {
            setState(() {
              _selectedCourseCode = null;
              _studentSearchQuery = '';
              _studentSearchController.clear();
            });
          },
          icon: const Icon(Icons.arrow_back, size: 16),
          label: const Text('Back to Course Overview'),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 12),

        // 1. Selected Course Banner Card
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFD4C9B4)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A0F1F3D),
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c['code']?.toString() ?? '',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF94A3B8),
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          c['course']?.toString() ?? '',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: statusBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: chartColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildMiniStaffStatChip(
                        icon: Icons.check_circle_rounded,
                        iconColor: const Color(0xFF16A34A),
                        bgColor: const Color(0xFFDCFCE7),
                        textColor: const Color(0xFF166534),
                        count: int.tryParse(c['total_present']?.toString() ?? c['total_attended']?.toString() ?? '0') ?? 0,
                        label: 'Present',
                      ),
                      const SizedBox(width: 4),
                      _buildMiniStaffStatChip(
                        icon: Icons.cancel_rounded,
                        iconColor: const Color(0xFFDC2626),
                        bgColor: const Color(0xFFFEE2E2),
                        textColor: const Color(0xFF991B1B),
                        count: int.tryParse(c['total_absent']?.toString() ?? '0') ?? 0,
                        label: 'Absent',
                      ),
                      const SizedBox(width: 4),
                      _buildMiniStaffStatChip(
                        icon: Icons.event_busy_rounded,
                        iconColor: const Color(0xFFEA580C),
                        bgColor: const Color(0xFFFFF7ED),
                        textColor: const Color(0xFFEA580C),
                        borderColor: const Color(0xFFFED7AA),
                        count: int.tryParse(c['total_leave']?.toString() ?? '0') ?? 0,
                        label: 'Leave',
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Divider(color: Color(0xFFE2E8F0), height: 1),
              const SizedBox(height: 14),
              Wrap(
                spacing: 24,
                runSpacing: 10,
                children: [
                  _buildStatItem('ENROLLED', '$totalStudents'),
                  _buildStatItem('CLASSES PASSED', '$classesPassed'),
                  _buildStatItem('TOTAL ATTENDED', '$totalAttended'),
                  _buildStatItem('SAFE (≥80%)', '$studentsSafe'),
                  _buildStatItem('AT RISK (<80%)', '$studentsAtRisk'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        // 2. Course Teaching Slots (Standard Scheduled Slots)
        Row(
          children: [
            const Icon(Icons.calendar_today_rounded, size: 18, color: Color(0xFF0F1F3D)),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Course Teaching Slots',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F1F3D),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${slots.length}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (slots.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFD4C9B4)),
            ),
            alignment: Alignment.center,
            child: const Text(
              'No regular teaching slots configured for this course.',
              style: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
            ),
          )
        else
          ...slots.map((slot) {
            final slotType = slot['type']?.toString() ?? 'Lecture';
            final typeColor = kTypeColors[slotType] ?? const Color(0xFF64748B);
            final timeRange = TimetableExportService.formatClassTimeRange(slot['time_slot']?.toString() ?? '');

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFD4C9B4)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: typeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      slotType,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: typeColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${slot['day_of_week']} $timeRange',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Room: ${slot['room']} · Group: ${slot['class_group']}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),

        // 3. Replacement Class (if yes) - Placed directly under Course Teaching Slots
        if (replacementClasses.isNotEmpty) ...[
          const SizedBox(height: 24),
          Row(
            children: [
              const Icon(Icons.event_repeat_rounded, size: 20, color: Color(0xFF4338CA)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Replacement Classes (Staff Notice)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F1F3D),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFC7D2FE)),
                ),
                child: Text(
                  activeReplacements.isNotEmpty
                      ? '${activeReplacements.length} Active'
                      : '${passedReplacements.length} Passed',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF4338CA),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Approved replacement classes scheduled for this course. Notice specific replacement date and week below:',
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 12),
          // Only show active replacement classes on the main replacement card
          if (activeReplacements.isNotEmpty)
            ...activeReplacements.map((rep) => _buildReplacementNoticeCard(rep, isPassed: false))
          else if (passedReplacements.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.check_circle_outline_rounded, size: 18, color: Color(0xFF64748B)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'No upcoming active replacement classes. All scheduled replacements have passed.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),

          // Replacement already passed will show a history to expand under the replacement card
          if (passedReplacements.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  leading: const Icon(Icons.history_rounded, size: 20, color: Color(0xFF64748B)),
                  title: Text(
                    'Past Replacement Classes History (${passedReplacements.length})',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                  subtitle: const Text(
                    'Tap to view replacement sessions already passed',
                    style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
                  children: passedReplacements.map((rep) => _buildReplacementNoticeCard(rep, isPassed: true)).toList(),
                ),
              ),
            ),
        ],

        // 4. Enrolled Students Attendance - Placed under replacement class (if yes)
        const SizedBox(height: 24),
        Row(
          children: [
            const Icon(Icons.people_alt_rounded, size: 18, color: Color(0xFF0F1F3D)),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Enrolled Students Attendance',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F1F3D),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${students.length}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Tap any student card to view full attendance history and edit class attendance status.',
          style: TextStyle(
            fontSize: 12,
            color: Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 12),

        // Real-time Search Box for Enrolled Students
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFCBD5E1)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x06000000),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: TextField(
            controller: _studentSearchController,
            onChanged: (val) {
              setState(() {
                _studentSearchQuery = val.trim();
              });
            },
            decoration: InputDecoration(
              hintText: 'Search student by name or student ID...',
              hintStyle: const TextStyle(
                fontSize: 13,
                color: Color(0xFF94A3B8),
              ),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: Color(0xFF64748B),
                size: 20,
              ),
              suffixIcon: _studentSearchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18, color: Color(0xFF94A3B8)),
                      onPressed: () {
                        _studentSearchController.clear();
                        setState(() {
                          _studentSearchQuery = '';
                        });
                      },
                    )
                  : null,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
        ),
        const SizedBox(height: 14),

        if (students.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFD4C9B4)),
            ),
            alignment: Alignment.center,
            child: const Text(
              'No students currently enrolled in this course.',
              style: TextStyle(
                fontSize: 14,
                color: Color(0xFF94A3B8),
                fontWeight: FontWeight.w500,
              ),
            ),
          )
        else if (filteredStudents.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFD4C9B4)),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.search_off_rounded, size: 32, color: Color(0xFF94A3B8)),
                const SizedBox(height: 8),
                Text(
                  'No students found matching "$_studentSearchQuery"',
                  style: const TextStyle(
                    fontSize: 14,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          )
        else
          ...filteredStudents.map((st) {
            final stPct = int.tryParse(st['percentage']?.toString() ?? '0') ?? 0;
            final stSafe = stPct >= 80;
            final stColor = stSafe ? const Color(0xFF166534) : const Color(0xFFDC2626);
            final stBg = stSafe ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2);

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFD4C9B4)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x060F1F3D),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _openStudentDetailsModal(st, c),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: const Color(0xFFEDE6D6),
                          child: Text(
                            (st['name']?.toString() ?? 'S').substring(0, 1).toUpperCase(),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F1F3D),
                              fontSize: 14,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                st['name']?.toString() ?? 'Student',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F1F3D),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${st['student_id']} · Group ${st['class_group']}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                  fontFamily: 'monospace',
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  _buildMiniStaffStatChip(
                                    icon: Icons.check_circle_rounded,
                                    iconColor: const Color(0xFF16A34A),
                                    bgColor: const Color(0xFFDCFCE7),
                                    textColor: const Color(0xFF166534),
                                    count: int.tryParse(st['present_count']?.toString() ?? '0') ?? 0,
                                    label: 'Present',
                                  ),
                                  const SizedBox(width: 4),
                                  _buildMiniStaffStatChip(
                                    icon: Icons.cancel_rounded,
                                    iconColor: const Color(0xFFDC2626),
                                    bgColor: const Color(0xFFFEE2E2),
                                    textColor: const Color(0xFF991B1B),
                                    count: int.tryParse(st['absent_count']?.toString() ?? '0') ?? 0,
                                    label: 'Absent',
                                  ),
                                  const SizedBox(width: 4),
                                  _buildMiniStaffStatChip(
                                    icon: Icons.event_busy_rounded,
                                    iconColor: const Color(0xFFEA580C),
                                    bgColor: const Color(0xFFFFF7ED),
                                    textColor: const Color(0xFFEA580C),
                                    borderColor: const Color(0xFFFED7AA),
                                    count: int.tryParse(st['leave_count']?.toString() ?? '0') ?? 0,
                                    label: 'Leave',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: stBg,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '$stPct% · ${stSafe ? "Safe" : "At Risk"}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: stColor,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Attended ${st['attended']} / ${st['classes_passed']} classes',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF94A3B8),
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  void _openStudentDetailsModal(Map<String, dynamic> student, Map<String, dynamic> course) {
    showDialog(
      context: context,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (dialogCtx, setModalState) {
            final stPct = int.tryParse(student['percentage']?.toString() ?? '0') ?? 0;
            final isSafe = stPct >= 80;
            final badgeBg = isSafe ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2);
            final badgeColor = isSafe ? const Color(0xFF166534) : const Color(0xFFDC2626);
            final sessions = (student['sessions'] as List<dynamic>? ?? []).where((s) {
              final status = s['status']?.toString().toLowerCase() ?? '';
              final isReplaced = s['is_replaced'] == true || status == 'replaced';
              return !isReplaced;
            }).toList();

            return Dialog(
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFD4C9B4)),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580, maxHeight: 720),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Modal Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 14, 12),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: const Color(0xFFEDE6D6),
                            child: Text(
                              (student['name']?.toString() ?? 'S').substring(0, 1).toUpperCase(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F1F3D),
                                fontSize: 16,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  student['name']?.toString() ?? 'Student Details',
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F1F3D),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'ID: ${student['student_id']} · Group: ${student['class_group']} · ${course['code']}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                            onPressed: () => Navigator.of(modalCtx).pop(),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: Color(0xFFE2E8F0)),

                    // Student Overall Attendance Stats Bar
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      color: const Color(0xFFFAF8F5),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
                            ),
                            child: Text(
                              '$stPct%',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: badgeColor,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '$stPct% Attendance',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: badgeColor,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: badgeBg,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        isSafe ? 'Safe' : 'At Risk',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: badgeColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    _buildMiniStaffStatChip(
                                      icon: Icons.check_circle_rounded,
                                      iconColor: const Color(0xFF16A34A),
                                      bgColor: const Color(0xFFDCFCE7),
                                      textColor: const Color(0xFF166534),
                                      count: int.tryParse(student['present_count']?.toString() ?? '0') ?? 0,
                                      label: 'Present',
                                    ),
                                    _buildMiniStaffStatChip(
                                      icon: Icons.cancel_rounded,
                                      iconColor: const Color(0xFFDC2626),
                                      bgColor: const Color(0xFFFEE2E2),
                                      textColor: const Color(0xFF991B1B),
                                      count: int.tryParse(student['absent_count']?.toString() ?? '0') ?? 0,
                                      label: 'Absent',
                                    ),
                                    _buildMiniStaffStatChip(
                                      icon: Icons.event_busy_rounded,
                                      iconColor: const Color(0xFFEA580C),
                                      bgColor: const Color(0xFFFFF7ED),
                                      textColor: const Color(0xFFEA580C),
                                      borderColor: const Color(0xFFFED7AA),
                                      count: int.tryParse(student['leave_count']?.toString() ?? '0') ?? 0,
                                      label: 'Leave',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: Color(0xFFE2E8F0)),

                    // Sessions List Title
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                      child: Row(
                        children: [
                          const Icon(Icons.history_rounded, size: 16, color: Color(0xFF0F1F3D)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Class Attendance Sessions (${sessions.length})',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F1F3D),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Tap Edit to modify',
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Scrollable Sessions List
                    Expanded(
                      child: sessions.isEmpty
                          ? const Center(
                              child: Text(
                                'No attendance sessions recorded yet.',
                                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                              itemCount: sessions.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 10),
                              itemBuilder: (ctx, idx) {
                                final sess = sessions[idx] as Map<String, dynamic>;
                                final sessStatus = sess['status']?.toString() ?? 'Absent';
                                final isReplacement = sess['is_replacement'] == true;
                                final weekNum = sess['week_number']?.toString() ?? '';
                                final formattedDate = sess['formatted_date']?.toString() ?? sess['session_date']?.toString() ?? '';
                                final timeSlot = sess['time_slot']?.toString() ?? '';
                                final type = sess['type']?.toString() ?? 'Lecture';
                                final room = sess['room']?.toString() ?? '';
                                final remark = sess['remark']?.toString() ?? '';

                                // Status styling
                                Color sBg;
                                Color sColor;
                                Color sBorder;
                                IconData sIcon;
                                switch (sessStatus) {
                                  case 'Present':
                                    sBg = const Color(0xFFDCFCE7);
                                    sColor = const Color(0xFF166534);
                                    sBorder = const Color(0xFF86EFAC);
                                    sIcon = Icons.check_circle_rounded;
                                    break;
                                  case 'Leave':
                                    sBg = const Color(0xFFFFF7ED);
                                    sColor = const Color(0xFFEA580C);
                                    sBorder = const Color(0xFFFED7AA);
                                    sIcon = Icons.event_busy_rounded;
                                    break;
                                  case 'Replaced':
                                    sBg = const Color(0xFFF1F5F9);
                                    sColor = const Color(0xFF64748B);
                                    sBorder = const Color(0xFFCBD5E1);
                                    sIcon = Icons.swap_horiz_rounded;
                                    break;
                                  case 'Scheduled':
                                  case 'Upcoming':
                                    sBg = const Color(0xFFDBEAFE);
                                    sColor = const Color(0xFF1D4ED8);
                                    sBorder = const Color(0xFF93C5FD);
                                    sIcon = Icons.schedule_rounded;
                                    break;
                                  case 'Absent':
                                  default:
                                    sBg = const Color(0xFFFEE2E2);
                                    sColor = const Color(0xFF991B1B);
                                    sBorder = const Color(0xFFFCA5A5);
                                    sIcon = Icons.cancel_rounded;
                                    break;
                                }

                                return Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isReplacement ? const Color(0xFF818CF8) : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          if (isReplacement) ...[
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              margin: const EdgeInsets.only(right: 6),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF4338CA),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: const Text(
                                                'REPLACEMENT',
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ] else ...[
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              margin: const EdgeInsets.only(right: 6),
                                              decoration: BoxDecoration(
                                                color: (kTypeColors[type] ?? const Color(0xFF64748B)).withValues(alpha: 0.12),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                type,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: kTypeColors[type] ?? const Color(0xFF64748B),
                                                ),
                                              ),
                                            ),
                                          ],
                                          if (weekNum.isNotEmpty)
                                            Text(
                                              'Week $weekNum · ',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF64748B),
                                              ),
                                            ),
                                          Expanded(
                                            child: Text(
                                              formattedDate,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0F1F3D),
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: sBg,
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(color: sBorder),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(sIcon, size: 12, color: sColor),
                                                const SizedBox(width: 3),
                                                Text(
                                                  sessStatus,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: sColor,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Text(
                                            '${TimetableExportService.formatClassTimeRange(timeSlot)} · Room: $room',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                          const Spacer(),
                                          // Edit Status Button (Leave status sessions are approved by Admin and cannot be edited)
                                          if (sessStatus != 'Replaced' && sessStatus != 'Leave')
                                            InkWell(
                                              onTap: () async {
                                                final updated = await _openEditSessionStatusDialog(student, sess, course);
                                                if (updated == true) {
                                                  setModalState(() {});
                                                }
                                              },
                                              borderRadius: BorderRadius.circular(4),
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFF1F5F9),
                                                  borderRadius: BorderRadius.circular(4),
                                                  border: Border.all(color: const Color(0xFFCBD5E1)),
                                                ),
                                                child: const Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(Icons.edit_outlined, size: 12, color: Color(0xFF334155)),
                                                    SizedBox(width: 4),
                                                    Text(
                                                      'Edit',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w700,
                                                        color: Color(0xFF334155),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (remark.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF8FAFC),
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(color: const Color(0xFFE2E8F0)),
                                          ),
                                          child: Text(
                                            'Note: $remark',
                                            style: const TextStyle(
                                              fontSize: 10,
                                              color: Color(0xFF64748B),
                                              fontStyle: FontStyle.italic,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<bool?> _openEditSessionStatusDialog(
    Map<String, dynamic> student,
    Map<String, dynamic> session,
    Map<String, dynamic> course,
  ) async {
    final bool isLeaveApproved = (session['status']?.toString() ?? '') == 'Leave';
    String currentStatus = session['status']?.toString() ?? 'Absent';
    if (currentStatus == 'Late') currentStatus = 'Present';
    if (!['Present', 'Absent', 'Leave'].contains(currentStatus)) {
      currentStatus = 'Absent';
    }
    String selectedStatus = currentStatus;
    final remarkCtrl = TextEditingController(text: session['remark']?.toString() ?? '');
    bool isSaving = false;

    return showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dCtx, setDState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFD4C9B4)),
              ),
              title: const Text(
                'Edit Class Attendance Status',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F1F3D),
                ),
              ),
              content: SizedBox(
                width: 380,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Target Session Information Card
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF8F5),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              student['name']?.toString() ?? '',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: Color(0xFF0F1F3D),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${student['student_id']} · Group ${student['class_group']}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF64748B),
                                fontFamily: 'monospace',
                              ),
                            ),
                            const Divider(height: 14, color: Color(0xFFE2E8F0)),
                            Text(
                              '${session['formatted_date'] ?? session['session_date']} · ${session['time_slot']}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF334155),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${session['type']} · Room: ${session['room']}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'ATTENDANCE STATUS',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF64748B),
                          fontFamily: 'monospace',
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: ['Present', 'Absent', 'Leave'].map((s) {
                          final isSelected = selectedStatus == s;
                          final isLeave = s == 'Leave';

                          if (isLeave) {
                            // Staff cannot click the Leave button.
                            // The Leave button will remain there, but only will show in orange when the leave application
                            // for the specific student is approved by admin. Staff can view but cannot edit.
                            final bool showOrange = isLeaveApproved;
                            final Color bg = showOrange ? const Color(0xFFFFF7ED) : const Color(0xFFF8FAFC);
                            final Color borderCol = showOrange ? const Color(0xFFFED7AA) : const Color(0xFFCBD5E1);
                            final Color textCol = showOrange ? const Color(0xFFEA580C) : const Color(0xFF94A3B8);

                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 3),
                                child: Tooltip(
                                  message: showOrange
                                      ? 'Leave approved by Admin (View-only)'
                                      : 'Leave status is granted only when approved by Admin',
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: bg,
                                      foregroundColor: textCol,
                                      side: BorderSide(
                                        color: borderCol,
                                        width: showOrange ? 1.8 : 1,
                                      ),
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    onPressed: null, // Disabled: staff can view Leave but cannot edit
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (showOrange) ...[
                                          const Icon(Icons.lock_outline, size: 12, color: Color(0xFFEA580C)),
                                          const SizedBox(width: 3),
                                        ],
                                        Text(
                                          s,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: textCol,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }

                          // Present and Absent
                          Color activeColor = s == 'Present' ? const Color(0xFF16A34A) : const Color(0xFFDC2626);
                          final bool isPresentOrAbsentDisabled = isLeaveApproved;

                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: Tooltip(
                                message: isPresentOrAbsentDisabled
                                    ? 'Cannot change to $s: Student is on approved Leave'
                                    : '',
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: isSelected ? activeColor.withValues(alpha: 0.12) : Colors.white,
                                    foregroundColor: isSelected ? activeColor : const Color(0xFF64748B),
                                    side: BorderSide(
                                      color: isSelected ? activeColor : const Color(0xFFCBD5E1),
                                      width: isSelected ? 1.8 : 1,
                                    ),
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: isPresentOrAbsentDisabled
                                      ? null
                                      : () {
                                          setDState(() {
                                            selectedStatus = s;
                                          });
                                        },
                                  child: Text(
                                    s,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: isSelected ? activeColor : const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Note: Staff can select Present or Absent. The Leave button is view-only and is granted exclusively when approved by Admin.',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF94A3B8),
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'REMARK / REASON',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF64748B),
                          fontFamily: 'monospace',
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: remarkCtrl,
                        decoration: InputDecoration(
                          hintText: 'e.g. Medical leave, Late arrival, Replacement makeup',
                          hintStyle: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF94A3B8),
                          ),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.of(ctx).pop(false),
                  child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F1F3D),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: (isSaving || isLeaveApproved)
                      ? null
                      : () async {
                          setDState(() => isSaving = true);
                          final slotId = session['slot_id']?.toString() ?? '';
                          final sid = student['student_id']?.toString() ?? '';
                          final sessDate = session['session_date']?.toString() ?? DateTime.now().toIso8601String().substring(0, 10);
                          final newRemark = remarkCtrl.text.trim();

                          try {
                            final res = await ApiService.updateStudentAttendanceStatus(
                              slotId: slotId,
                              studentUserId: sid,
                              status: selectedStatus,
                              sessionDate: sessDate,
                              remark: newRemark,
                            );

                            if (res['status'] == 'success' || res['attendance_status'] != null) {
                              // Update session locally
                              session['status'] = selectedStatus;
                              session['remark'] = newRemark;

                              // Recalculate student counts locally
                              final sessions = (student['sessions'] as List<dynamic>? ?? []);
                              int pCount = 0;
                              int lCount = 0;
                              int aCount = 0;
                              for (var ss in sessions) {
                                final st = ss['status']?.toString();
                                if (st == 'Present') {
                                  pCount++;
                                } else if (st == 'Leave') {
                                  lCount++;
                                } else if (st == 'Absent') {
                                  aCount++;
                                }
                              }
                              student['present_count'] = pCount;
                              student['leave_count'] = lCount;
                              student['attended'] = pCount + lCount;
                              final cPassed = int.tryParse(student['classes_passed']?.toString() ?? '0') ?? 0;
                              student['absent_count'] = cPassed > 0 ? (cPassed - (pCount + lCount)).clamp(0, 999) : aCount;
                              final newPct = cPassed > 0 ? (((pCount + lCount) / cPassed) * 100).round().clamp(0, 100) : 0;
                              student['percentage'] = newPct;
                              student['status'] = newPct >= 80 ? 'Safe' : 'At Risk';

                              // Re-fetch overall summary in background so all course cards update
                              _fetchStaffOverallSummary();

                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: const Color(0xFF166534),
                                    content: Text('Attendance updated to $selectedStatus for ${student['name']}'),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              }

                              if (dCtx.mounted) {
                                Navigator.of(dCtx).pop(true);
                              }
                            } else {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: const Color(0xFFDC2626),
                                    content: Text('Failed: ${res['message'] ?? 'Could not update status'}'),
                                  ),
                                );
                              }
                              setDState(() => isSaving = false);
                            }
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: const Color(0xFFDC2626),
                                  content: Text('Error updating attendance: $e'),
                                ),
                              );
                            }
                            setDState(() => isSaving = false);
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Save Status'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildStatItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: Color(0xFF94A3B8),
            letterSpacing: 0.8,
            fontFamily: 'monospace',
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F1F3D),
          ),
        ),
      ],
    );
  }

  Widget _buildDetailView() {
    if (_selectedSession == null) {
      return Center(
        child: TextButton(
          onPressed: () => setState(() => _view = 'sessions'),
          child: const Text('← Back to sessions'),
        ),
      );
    }
    final sess = _selectedSession!;
    final typeColor = kTypeColors[sess.type] ?? const Color(0xFF64748B);

    return RefreshIndicator(
      onRefresh: () async {
        await _fetchStaffSlots();
        if (_selectedSession != null) {
          await _fetchSessionStudents(_selectedSession!.id);
        }
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'STAFF PORTAL — DATA STRUCTURES LECTURER & TUTOR',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF94A3B8),
                  letterSpacing: 1.2,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Attendance\nManagement',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F1F3D),
                  letterSpacing: -0.5,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 8),

              // Back button
              InkWell(
                onTap: () {
                  setState(() {
                    _view = 'sessions';
                    _generatedCode = null;
                  });
                },
                borderRadius: BorderRadius.circular(6),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.arrow_back, size: 16, color: Color(0xFF64748B)),
                      SizedBox(width: 6),
                      Text(
                        'Back to Class Sessions',
                        style: TextStyle(
                          fontSize: 14,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Active Session Info Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFD4C9B4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: typeColor,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                sess.type,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (sess.isReplacement) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFF59E0B)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.swap_horiz_rounded, size: 13, color: Color(0xFFB45309)),
                                    SizedBox(width: 4),
                                    Text(
                                      'Replacement',
                                      style: TextStyle(
                                        color: Color(0xFFB45309),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          'Group: ${sess.group}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF94A3B8),
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${sess.subject} (${sess.code})',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F1F3D),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      children: [
                        Text('📅 ${sess.date}', style: const TextStyle(fontSize: 13, color: Color(0xFF64748B))),
                        Text('🕒 ${TimetableExportService.formatClassTimeRange(sess.time)}', style: const TextStyle(fontSize: 13, color: Color(0xFF64748B))),
                        Text('📍 ${sess.room}', style: const TextStyle(fontSize: 13, color: Color(0xFF64748B))),
                      ],
                    ),
                    const SizedBox(height: 16),

                    () {
                      final bool hasActiveCode = (_generatedCode != null && !_isCodeExpired && _remainingSeconds > 0);
                      final bool isDuringClass = _isDuringClass(sess.time);
                      final bool canGenerate = isDuringClass && !hasActiveCode && !_isGenerating;
                      final expiredCodes = _sessionCodes.where((c) => c['is_expired'] == true || (hasActiveCode && c['code'] != _generatedCode)).toList();

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (hasActiveCode) ...[
                            Center(
                              child: Column(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: widget.theme.primaryLight,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'ACTIVE CODE FOR STUDENTS · ROUND $_roundNumber',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: widget.theme.primary,
                                        fontFamily: 'monospace',
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 32,
                                      vertical: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: widget.theme.primaryLight,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: widget.theme.primary,
                                        width: 2,
                                      ),
                                    ),
                                    child: Text(
                                      _generatedCode!.length == 6
                                          ? '${_generatedCode!.substring(0, 3)}  ${_generatedCode!.substring(3)}'
                                          : _generatedCode!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 38,
                                        fontWeight: FontWeight.w800,
                                        color: widget.theme.primary,
                                        letterSpacing: 6,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFDCFCE7),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: const Color(0xFF86EFAC)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFF166534),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Active: ${_formatTimerString(_remainingSeconds)} remaining (15-min window)',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF166534),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Students must enter this 6-digit code within the 15-minute window to register.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 14),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.refresh, size: 16),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: const Color(0xFF475569),
                                          side: const BorderSide(color: Color(0xFFD4C9B4)),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                        ),
                                        onPressed: () {
                                          _fetchSessionStudents(sess.id);
                                          _checkActiveSessionCode(sess.id);
                                        },
                                        label: const Text('Refresh Attendance'),
                                      ),
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.timer_off_outlined, size: 16),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: const Color(0xFF991B1B),
                                          side: const BorderSide(color: Color(0xFFFCA5A5)),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                        ),
                                        onPressed: () async {
                                          _countdownTimer?.cancel();
                                          final currentSlotId = sess.id;
                                          final codeToExpire = _generatedCode;
                                          setState(() {
                                            _remainingSeconds = 0;
                                            _isCodeExpired = true;
                                            if (_generatedCode != null) {
                                              final idx = _sessionCodes.indexWhere((c) => c['code'] == _generatedCode);
                                              if (idx != -1) {
                                                _sessionCodes[idx]['is_expired'] = true;
                                              } else {
                                                _sessionCodes.add({
                                                  'code': _generatedCode!,
                                                  'round_number': _roundNumber,
                                                  'is_expired': true,
                                                });
                                              }
                                              _generatedCode = null;
                                            }
                                          });

                                          try {
                                            final res = await ApiService.endAttendanceCodeWindow(
                                              slotId: currentSlotId,
                                              attendanceCode: codeToExpire,
                                            );
                                            _sessionActiveCodeCache.remove(currentSlotId);
                                            if (res['all_codes'] != null && mounted) {
                                              final rawCodes = res['all_codes'] as List<dynamic>? ?? [];
                                              final parsedCodes = rawCodes.map((c) => Map<String, dynamic>.from(c as Map)).toList();
                                              setState(() {
                                                _sessionCodes = parsedCodes;
                                              });
                                            }
                                            await _checkActiveSessionCode(currentSlotId);
                                            await _fetchSessionStudents(currentSlotId);
                                            if (mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                const SnackBar(
                                                  backgroundColor: Color(0xFF991B1B),
                                                  content: Text('Attendance code window ended. Code has been expired.'),
                                                ),
                                              );
                                            }
                                          } catch (e) {
                                            debugPrint('Error ending attendance code window: $e');
                                          }
                                        },
                                        label: const Text('End 15-Min Window'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            const Divider(color: Color(0xFFE2E8F0), height: 1),
                          ],

                          const SizedBox(height: 16),

                          // Generate Code Button (Always 'Generate Code' only)
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              icon: const Icon(Icons.qr_code_2, size: 20),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: canGenerate ? widget.theme.primary : const Color(0xFFE2E8F0),
                                foregroundColor: canGenerate ? Colors.white : const Color(0xFF94A3B8),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                elevation: canGenerate ? 2 : 0,
                              ),
                              onPressed: canGenerate ? _generateCode : null,
                              label: Text(
                                _isGenerating ? 'Generating Code...' : 'Generate Code',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: canGenerate ? Colors.white : const Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),

                          if (!isDuringClass)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.schedule, size: 14, color: Color(0xFF94A3B8)),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Generate Code only available during class time (${TimetableExportService.formatClassTimeRange(sess.time)})',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF94A3B8),
                                        fontWeight: FontWeight.w500,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (hasActiveCode)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.lock_clock, size: 14, color: Color(0xFF64748B)),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Current code is active (${_formatTimerString(_remainingSeconds)} remaining). Button will enable after it expires.',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF64748B),
                                        fontWeight: FontWeight.w500,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // Expired Codes List under 'Generate Code'
                          if (expiredCodes.isNotEmpty) ...[
                            const SizedBox(height: 20),
                            const Divider(color: Color(0xFFE2E8F0), height: 1),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                const Icon(Icons.history, size: 16, color: Color(0xFF64748B)),
                                const SizedBox(width: 6),
                                Text(
                                  'Expired Attendance Codes (${expiredCodes.length})',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ...expiredCodes.map((codeItem) {
                              final codeStr = codeItem['code']?.toString() ?? '';
                              final formattedCode = codeStr.length == 6
                                  ? '${codeStr.substring(0, 3)}  ${codeStr.substring(3)}'
                                  : codeStr;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEDE6D6),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'Round ${codeItem['round_number'] ?? 1}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF0F1F3D),
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Text(
                                      formattedCode,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF64748B),
                                        letterSpacing: 2,
                                      ),
                                    ),
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEE2E2),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFFFCA5A5)),
                                      ),
                                      child: const Text(
                                        'Expired',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF991B1B),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ],
                      );
                    }(),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Student Attendance Roster Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFD4C9B4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Student Attendance Roster',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F1F3D),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Total Enrolled: ${sess.totalStudents} Students',
                      style: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                    ),
                    const SizedBox(height: 14),

                    // Quick actions
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_selectedStudentIds.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F1F3D),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 15),
                                const SizedBox(width: 6),
                                Text(
                                  '${_selectedStudentIds.length} Selected',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () => setState(() => _selectedStudentIds.clear()),
                                  child: const Icon(Icons.close_rounded, color: Colors.white70, size: 15),
                                ),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFFDCFCE7),
                              foregroundColor: const Color(0xFF166534),
                              side: const BorderSide(color: Color(0xFF86EFAC)),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: () => _markSelected('Present'),
                            icon: const Icon(Icons.check, size: 16),
                            label: Text('Mark Selected as Present (${_selectedStudentIds.length})'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFFFEE2E2),
                              foregroundColor: const Color(0xFF991B1B),
                              side: const BorderSide(color: Color(0xFFFCA5A5)),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: _showMarkSelectedAbsentDialog,
                            icon: const Icon(Icons.close, size: 16),
                            label: Text('Mark Selected as Absent (${_selectedStudentIds.length})'),
                          ),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF64748B),
                              side: const BorderSide(color: Color(0xFFCBD5E1)),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: () => setState(() => _selectedStudentIds.clear()),
                            child: const Text('Deselect All', style: TextStyle(fontSize: 12)),
                          ),
                        ] else ...[
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFFDCFCE7),
                              foregroundColor: const Color(0xFF166534),
                              side: const BorderSide(color: Color(0xFF86EFAC)),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: () => _markAll('Present'),
                            icon: const Icon(Icons.check, size: 16),
                            label: const Text('Mark All Present'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFFFEE2E2),
                              foregroundColor: const Color(0xFF991B1B),
                              side: const BorderSide(color: Color(0xFFFCA5A5)),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: () => _markAll('Absent'),
                            icon: const Icon(Icons.close, size: 16),
                            label: const Text('Mark All Absent'),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF0F1F3D),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            onPressed: () {
                              setState(() {
                                _selectedStudentIds = _students.map((s) => s.id).toSet();
                              });
                            },
                            icon: const Icon(Icons.select_all_rounded, size: 16),
                            label: const Text('Select All Students', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Roster Table
                    LayoutBuilder(
                      builder: (context, constraints) {
                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: constraints.maxWidth),
                            child: DataTable(
                              showCheckboxColumn: true,
                              onSelectAll: (val) {
                                setState(() {
                                  if (val == true) {
                                    _selectedStudentIds = _students.map((s) => s.id).toSet();
                                  } else {
                                    _selectedStudentIds.clear();
                                  }
                                });
                              },
                              dataRowMinHeight: 58,
                              dataRowMaxHeight: 70,
                              columnSpacing: 24,
                              horizontalMargin: 16,
                              headingRowColor: WidgetStateProperty.all(const Color(0xFFFAF8F5)),
                              headingTextStyle: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF94A3B8),
                                letterSpacing: 0.8,
                              ),
                              columns: const [
                                DataColumn(label: Text('NO.')),
                                DataColumn(label: Text('STUDENT NAME')),
                                DataColumn(label: Text('STATUS')),
                              ],
                              rows: _students.asMap().entries.map((entry) {
                                final i = entry.key;
                                final st = entry.value;

                                return DataRow(
                                  selected: _selectedStudentIds.contains(st.id),
                                  onSelectChanged: (selected) {
                                    setState(() {
                                      if (selected == true) {
                                        _selectedStudentIds.add(st.id);
                                      } else {
                                        _selectedStudentIds.remove(st.id);
                                      }
                                    });
                                  },
                                  cells: [
                                    DataCell(
                                      Text(
                                        '${i + 1}',
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12,
                                          color: Color(0xFF94A3B8),
                                        ),
                                      ),
                                      onTap: () => _openEditModal(st),
                                    ),
                                    DataCell(
                                      Text(
                                        st.name,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0F1F3D),
                                        ),
                                      ),
                                      onTap: () => _openEditModal(st),
                                    ),
                                    DataCell(
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 6),
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: Builder(
                                            builder: (context) {
                                              final isOver = _isClassOver(sess.time);
                                              final bool hasTakenCode =
                                                  (st.status == 'Present' || st.status == 'Late');
                                              final bool isLeave = st.status == 'Leave';

                                              // If no status just show empty, the status badge only appears when:
                                              // 1. student takes attendance (Present)
                                              // 2. leave approved (Leave)
                                              // 3. after the class duration, all unmarked status show Absent
                                              final String effectiveStatus;

                                              if (isLeave) {
                                                effectiveStatus = 'Leave';
                                              } else if (hasTakenCode) {
                                                effectiveStatus =
                                                    st.status == 'Late' ? 'Late' : 'Present';
                                              } else if (st.hasRecord && st.status == 'Absent') {
                                                effectiveStatus = 'Absent';
                                              } else if (isOver) {
                                                effectiveStatus = 'Absent';
                                              } else {
                                                effectiveStatus = '';
                                              }

                                              if (effectiveStatus.isEmpty) {
                                                return const SizedBox.shrink();
                                              }

                                              final style = kStatusStyles[effectiveStatus] ??
                                                  kStatusStyles['Absent']!;

                                              return Column(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 4,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: style['bg'],
                                                      borderRadius: BorderRadius.circular(6),
                                                      border: Border.all(color: style['border']),
                                                    ),
                                                    child: Text(
                                                      effectiveStatus,
                                                      style: TextStyle(
                                                        color: style['text'],
                                                        fontSize: 12,
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    st.registeredTime.isEmpty
                                                        ? '—'
                                                        : st.registeredTime,
                                                    style: const TextStyle(
                                                      fontFamily: 'monospace',
                                                      fontSize: 11,
                                                      color: Color(0xFF94A3B8),
                                                    ),
                                                  ),
                                                ],
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                      onTap: () => _openEditModal(st),
                                    ),
                                  ],
                                );
                              }).toList(),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

  Widget _buildMiniStaffStatChip({
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required Color textColor,
    Color? borderColor,
    required int count,
    required String label,
  }) {
    return Tooltip(
      message: '$label: $count',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: borderColor ?? bgColor, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 10, color: iconColor),
            const SizedBox(width: 2.5),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
