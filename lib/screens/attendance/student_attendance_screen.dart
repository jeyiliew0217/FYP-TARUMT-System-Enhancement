import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/attendance_models.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/timetable_export_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/widgets/donut_chart_widget.dart';

class StudentAttendanceScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;
  final String? initialSelectedCourseCode;

  const StudentAttendanceScreen({
    super.key,
    required this.user,
    required this.theme,
    this.initialSelectedCourseCode,
  });

  @override
  State<StudentAttendanceScreen> createState() =>
      _StudentAttendanceScreenState();
}

class _StudentAttendanceScreenState extends State<StudentAttendanceScreen> {
  late String _tab; // 'registration', 'today', 'overall'
  String? _selectedCourseCode;
  String _code = '';
  bool _submitted = false;
  String _codeError = '';
  String? _markedCourseInfo;

  List<CourseAttendance> _courseList = [];
  List<dynamic> _markedHistory = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _selectedCourseCode = widget.initialSelectedCourseCode;
    _tab = _selectedCourseCode != null ? 'overall' : 'registration';
    _fetchAttendanceData();
  }

  Future<void> _fetchAttendanceData() async {
    setState(() => _isLoading = true);
    try {
      final summary = await ApiService.getStudentAttendanceSummary(studentId: widget.user.id);
      final history = await ApiService.getStudentAttendanceHistory(studentId: widget.user.id);

      if (summary.isNotEmpty) {
        final colors = [
          const Color(0xFF166534),
          const Color(0xFF7C3AED),
          const Color(0xFF0E7490),
          const Color(0xFFC8860A),
        ];

        final mapped = summary.asMap().entries.map((entry) {
          final idx = entry.key;
          final item = entry.value;
          final attendedVal = int.tryParse(item['attended']?.toString() ?? '0') ?? 0;
          final classesPassedVal = int.tryParse(item['classes_passed']?.toString() ?? item['total']?.toString() ?? '0') ?? 0;
          final presentVal = int.tryParse(item['present_count']?.toString() ?? '') ?? attendedVal;
          final leaveVal = int.tryParse(item['leave_count']?.toString() ?? '0') ?? 0;
          final absentVal = int.tryParse(item['absent_count']?.toString() ?? '') ??
              (classesPassedVal > attendedVal ? classesPassedVal - attendedVal : 0);
          final pctVal = int.tryParse(item['percentage']?.toString() ?? '');
          final attendedHrs = double.tryParse(item['attended_hours']?.toString() ?? '');
          final totalHrs = double.tryParse(item['total_hours']?.toString() ?? '');
          return CourseAttendance(
            course: item['course']?.toString() ?? '',
            code: item['code']?.toString() ?? '',
            color: colors[idx % colors.length],
            attended: attendedVal,
            classesPassed: classesPassedVal,
            presentCount: presentVal,
            absentCount: absentVal,
            leaveCount: leaveVal,
            percentageOverride: pctVal,
            attendedHours: attendedHrs,
            totalHours: totalHrs,
          );
        }).toList();

        if (mounted) {
          setState(() {
            _courseList = mapped;
            _markedHistory = history;
            _isLoading = false;
          });
        }
        return;
      }
    } catch (e) {
      debugPrint('Error fetching attendance from DB: $e');
    }

    if (mounted) {
      setState(() {
        _courseList = [];
        _isLoading = false;
      });
    }
  }

  Future<void> _handleKey(String key) async {
    if (key == 'del') {
      setState(() {
        if (_code.isNotEmpty) {
          _code = _code.substring(0, _code.length - 1);
        }
        _codeError = '';
      });
    } else if (key == 'tick') {
      if (_code.length == 6) {
        setState(() => _codeError = '');
        final res = await ApiService.markAttendance(
          studentUserId: widget.user.id,
          attendanceCode: _code,
        );

        if (!mounted) return;

        if (res['status'] == 'success') {
          setState(() {
            _submitted = true;
            _codeError = '';
            final subj = res['subject']?.toString() ?? 'Class Session';
            final cType = res['type']?.toString() ?? '';
            final cCode = res['course_code']?.toString() ?? '';
            final time = res['formatted_time']?.toString() ?? '';
            _markedCourseInfo = '$subj ($cType)${cCode.isNotEmpty ? " · $cCode" : ""}${time.isNotEmpty ? " · Marked at $time" : ""}';
          });
          _fetchAttendanceData();
        } else {
          final isExpired = res['code_expired'] == true;
          setState(() {
            _codeError = isExpired
                ? (res['message']?.toString() ?? 'This attendance code has expired (valid for 15 minutes only). Please wait for your lecturer to generate the next attendance code.')
                : (res['message']?.toString() ?? 'Failed to mark attendance');
          });
        }
      } else {
        setState(() {
          _codeError = 'Enter the complete 6-digit code';
        });
      }
    } else if (_code.length < 6) {
      setState(() {
        _code += key;
        _codeError = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(),
        ),
      );
    }

    final today = DateFormat('EEEE, d MMMM yyyy').format(DateTime.now());
    final activeCourses = _courseList;
    final selectedCourse = (_selectedCourseCode != null && activeCourses.isNotEmpty)
        ? activeCourses.firstWhere(
            (c) => c.code == _selectedCourseCode,
            orElse: () => activeCourses.first,
          )
        : null;

    final historyRecords = _selectedCourseCode != null
        ? _markedHistory.where((item) {
            final rawStatus = item['status']?.toString().toLowerCase() ?? '';
            final isReplaced = item['is_replaced'] == true || rawStatus == 'replaced';
            return item['course_code'] == _selectedCourseCode && !isReplaced;
          }).map((item) {
            final dateStr = item['session_date']?.toString() ?? '';
            String dayName = '';
            try {
              if (dateStr.isNotEmpty) {
                final parsed = DateTime.parse(dateStr);
                dayName = DateFormat('EEEE').format(parsed);
              }
            } catch (_) {}
            final rawStatus = item['status']?.toString().toLowerCase() ?? '';
            final String historyStatus;
            if (rawStatus == 'present') {
              historyStatus = 'taken';
            } else if (rawStatus == 'leave') {
              historyStatus = 'leave';
            } else if (rawStatus == 'replaced') {
              historyStatus = 'replaced';
            } else if (rawStatus == 'scheduled' || rawStatus == 'upcoming') {
              historyStatus = 'upcoming';
            } else {
              historyStatus = 'absent';
            }
            final rawTime = item['time_slot']?.toString() ?? item['formatted_time']?.toString() ?? '';
            final displayTime = TimetableExportService.formatClassTimeRange(rawTime);
            return AttendanceHistoryItem(
              date: dateStr,
              day: dayName,
              time: displayTime.isNotEmpty ? displayTime : (item['formatted_time']?.toString() ?? ''),
              type: item['type']?.toString() ?? 'Class',
              room: item['room']?.toString() ?? '',
              status: historyStatus,
              remark: item['remark']?.toString(),
              isReplacement: item['is_replacement'] == true,
              weekNumber: int.tryParse(item['week_number']?.toString() ?? ''),
            );
          }).toList()
        : <AttendanceHistoryItem>[];

    return RefreshIndicator(
      onRefresh: _fetchAttendanceData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Text(
                today.toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF94A3B8),
                  letterSpacing: 1,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Attendance',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F1F3D),
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 16),

              // Tab Switcher
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDE6D6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTabButton(id: 'registration', label: 'Registration'),
                    _buildTabButton(id: 'today', label: 'Today'),
                    _buildTabButton(id: 'overall', label: 'Overall'),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // ─── TAB: REGISTRATION ──────────────────────────────────
              if (_tab == 'registration') ...[
                if (_submitted)
                  Center(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 380),
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFD4C9B4)),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black12,
                            blurRadius: 16,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFFDCFCE7),
                            ),
                            child: const Icon(
                              Icons.check,
                              size: 32,
                              color: Color(0xFF166534),
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Attendance Registered',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F1F3D),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _markedCourseInfo ?? 'Attendance marked successfully',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                          const SizedBox(height: 24),
                          ElevatedButton(
                            onPressed: () {
                              setState(() {
                                _submitted = false;
                                _code = '';
                              });
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: widget.theme.primary,
                              foregroundColor: const Color(0xFFF5F0E8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: const Text(
                              'Register Another',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: Column(
                        children: [
                          const Text(
                            'Enter the 6-digit code provided by your lecturer.',
                            style: TextStyle(
                              fontSize: 14,
                              color: Color(0xFF64748B),
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 14),

                          const SizedBox(height: 10),

                          // 6 Digit PIN Boxes
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(6, (i) {
                              final filled = i < _code.length;
                              final char = filled ? _code[i] : '';
                              return Container(
                                width: 44,
                                height: 52,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                decoration: BoxDecoration(
                                  color: filled
                                      ? widget.theme.primaryLight
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: filled
                                        ? widget.theme.primary
                                        : const Color(0xFFD4C9B4),
                                    width: 2,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  char,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    color: widget.theme.primary,
                                  ),
                                ),
                              );
                            }),
                          ),
                          if (_codeError.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            () {
                              final isLeave = _codeError.toLowerCase().contains('leave');
                              final bgColor = isLeave ? const Color(0xFFEFF6FF) : const Color(0xFFFEF2F2);
                              final borderColor = isLeave ? const Color(0xFFBFDBFE) : const Color(0xFFFCA5A5);
                              final textColor = isLeave ? const Color(0xFF1D4ED8) : const Color(0xFF991B1B);
                              final icon = isLeave ? Icons.info_outline_rounded : Icons.error_outline_rounded;

                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: bgColor,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      icon,
                                      color: textColor,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _codeError,
                                        style: TextStyle(
                                          color: textColor,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }(),
                          ],
                          const SizedBox(height: 24),

                          // 3x4 Custom Keypad (1-9, del, 0, check)
                          GridView.count(
                            crossAxisCount: 3,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 1.4,
                            children: [
                              '1', '2', '3',
                              '4', '5', '6',
                              '7', '8', '9',
                              'del', '0', 'tick',
                            ].map((key) {
                              final isTick = key == 'tick';
                              final isDel = key == 'del';

                              return Material(
                                color: isTick
                                    ? widget.theme.primary
                                    : (isDel
                                        ? const Color(0xFFF0EBE1)
                                        : Colors.white),
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                  onTap: () => _handleKey(key),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: isTick
                                          ? null
                                          : Border.all(
                                              color: const Color(0xFFD4C9B4),
                                              width: 1.5,
                                            ),
                                    ),
                                    alignment: Alignment.center,
                                    child: isTick
                                        ? const Icon(
                                            Icons.check,
                                            color: Colors.white,
                                            size: 26,
                                          )
                                        : (isDel
                                            ? const Icon(
                                                Icons.backspace_outlined,
                                                color: Color(0xFF0F1F3D),
                                                size: 22,
                                              )
                                            : Text(
                                                key,
                                                style: const TextStyle(
                                                  fontFamily: 'monospace',
                                                  fontSize: 22,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF0F1F3D),
                                                ),
                                              )),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],

              // ─── TAB: TODAY ──────────────────────────────────────────
              if (_tab == 'today') ...[
                const Text(
                  'Classes you have registered attendance for today.',
                  style: TextStyle(fontSize: 14, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 16),

                () {
                  final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
                  final todayPresentRecords = _markedHistory.where((item) {
                    final isToday = item['session_date']?.toString() == todayStr;
                    final st = item['status']?.toString().toLowerCase();
                    final isCounted = st == 'present' || st == 'leave';
                    return isToday && isCounted;
                  }).toList();

                  if (todayPresentRecords.isNotEmpty) {
                    return Column(
                      children: todayPresentRecords.map((item) {
                        final courseName = item['subject']?.toString() ?? 'Class Session';
                        final courseCode = item['course_code']?.toString() ?? '';
                        final time = item['formatted_time']?.toString() ?? '';
                        final room = item['room']?.toString() ?? '';
                        final status = item['status']?.toString() ?? 'Present';
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          color: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: const BorderSide(color: Color(0xFFD4C9B4)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xFFDCFCE7),
                                  ),
                                  child: const Icon(
                                    Icons.check,
                                    size: 20,
                                    color: Color(0xFF166534),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        courseName,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF0F1F3D),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$courseCode · $time · $room',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF94A3B8),
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDCFCE7),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    status.toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF166534),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  }

                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                    ),
                    child: const Center(
                      child: Text(
                        'No attendance registered for today yet.',
                        style: TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
                      ),
                    ),
                  );
                }(),
              ],

              // ─── TAB: OVERALL ────────────────────────────────────────
              if (_tab == 'overall') ...[
                if (_selectedCourseCode != null && selectedCourse != null) ...[
                  // Drill-down course detail view
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _selectedCourseCode = null;
                      });
                    },
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('Back to Course Overview'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Selected Course Banner Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                    ),
                    child: Row(
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            DonutChartWidget(
                              percentage: selectedCourse.percentage,
                              color: selectedCourse.chartColor,
                              size: 78,
                            ),
                            const SizedBox(height: 8),
                            _buildCountStatsRow(
                              present: selectedCourse.presentCount,
                              absent: selectedCourse.absentCount,
                              leave: selectedCourse.leaveCount,
                            ),
                          ],
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                selectedCourse.code,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF94A3B8),
                                  fontFamily: 'monospace',
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                selectedCourse.course,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F1F3D),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: selectedCourse.statusBgColor,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  selectedCourse.statusText,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: selectedCourse.statusTextColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Session History List
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          color: const Color(0xFFF8F5EF),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: const Text(
                            'Attendance History',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F1F3D),
                            ),
                          ),
                        ),
                        if (historyRecords.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(
                              child: Text(
                                'No session history recorded.',
                                style: TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          )
                        else
                          ...historyRecords.asMap().entries.map((entry) {
                            final i = entry.key;
                            final item = entry.value;
                            final isTaken = item.status == 'taken';
                            final isLeave = item.status == 'leave';
                            final isReplaced = item.status == 'replaced';
                            final isUpcoming = item.status == 'upcoming';
                            final isReplacementType = item.type.toLowerCase().contains('replacement');

                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                border: i == historyRecords.length - 1
                                    ? null
                                    : const Border(
                                        bottom: BorderSide(
                                          color: Color(0xFFF0EBE1),
                                        ),
                                      ),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              '${item.date} (${item.day})',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF0F1F3D),
                                                fontFamily: 'monospace',
                                              ),
                                            ),
                                            if (isReplacementType) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFEEF2FF),
                                                  borderRadius: BorderRadius.circular(4),
                                                  border: Border.all(color: const Color(0xFFC7D2FE)),
                                                ),
                                                child: const Text(
                                                  'REPLACEMENT',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF4338CA),
                                                    letterSpacing: 0.5,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${item.type} · ${item.time} · ${item.room}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                        if (item.remark != null && item.remark!.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              Icon(
                                                isLeave
                                                    ? Icons.event_busy_rounded
                                                    : (isReplaced
                                                        ? Icons.sync_alt_rounded
                                                        : (isReplacementType
                                                            ? Icons.event_repeat_rounded
                                                            : Icons.info_outline_rounded)),
                                                size: 13,
                                                color: isLeave
                                                    ? const Color(0xFFEA580C)
                                                    : (isReplaced
                                                        ? const Color(0xFF64748B)
                                                        : (isReplacementType
                                                            ? const Color(0xFF4338CA)
                                                            : const Color(0xFF64748B))),
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Text(
                                                  '${isLeave ? "Reason: " : (isReplaced ? "" : "Note: ")}${item.remark}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontStyle: FontStyle.italic,
                                                    color: isLeave
                                                        ? const Color(0xFFEA580C)
                                                        : (isReplaced
                                                            ? const Color(0xFF64748B)
                                                            : (isReplacementType
                                                                ? const Color(0xFF4338CA)
                                                                : const Color(0xFF64748B))),
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isTaken
                                          ? const Color(0xFFDCFCE7)
                                          : (isLeave
                                              ? const Color(0xFFFFF7ED)
                                              : (isReplaced
                                                  ? const Color(0xFFF1F5F9)
                                                  : (isUpcoming
                                                      ? const Color(0xFFEFF6FF)
                                                      : const Color(0xFFFEE2E2)))),
                                      borderRadius: BorderRadius.circular(6),
                                      border: isLeave
                                          ? Border.all(color: const Color(0xFFFED7AA))
                                          : (isReplaced
                                              ? Border.all(color: const Color(0xFFCBD5E1))
                                              : (isUpcoming
                                                  ? Border.all(color: const Color(0xFFBFDBFE))
                                                  : null)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isLeave) ...[
                                          const Icon(
                                            Icons.event_busy_rounded,
                                            size: 12,
                                            color: Color(0xFFEA580C),
                                          ),
                                          const SizedBox(width: 4),
                                        ] else if (isReplaced) ...[
                                          const Icon(
                                            Icons.sync_alt_rounded,
                                            size: 12,
                                            color: Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 4),
                                        ] else if (isUpcoming) ...[
                                          const Icon(
                                            Icons.schedule_rounded,
                                            size: 12,
                                            color: Color(0xFF1D4ED8),
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          isTaken
                                              ? 'PRESENT'
                                              : (isLeave
                                                  ? 'LEAVE'
                                                  : (isReplaced
                                                      ? 'REPLACED'
                                                      : (isUpcoming ? 'SCHEDULED' : 'ABSENT'))),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: isTaken
                                                ? const Color(0xFF166534)
                                                : (isLeave
                                                    ? const Color(0xFFEA580C)
                                                    : (isReplaced
                                                        ? const Color(0xFF475569)
                                                        : (isUpcoming
                                                            ? const Color(0xFF1D4ED8)
                                                            : const Color(0xFF991B1B)))),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ] else if (activeCourses.isEmpty) ...[
                    // Empty state when student has no enrolled courses
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFD4C9B4)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: const BoxDecoration(
                              color: Color(0xFFF1F5F9),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.school_outlined, size: 40, color: Color(0xFF94A3B8)),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'No enrolled courses found for this semester',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F1F3D),
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Once you are enrolled in courses, your overall attendance percentages and course records will appear here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    // Grid of all courses
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 420,
                        mainAxisExtent: 168,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                      ),
                      itemCount: activeCourses.length,
                      itemBuilder: (context, idx) {
                        final ca = activeCourses[idx];
                        return Card(
                          color: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: const BorderSide(color: Color(0xFFD4C9B4)),
                          ),
                          elevation: 0,
                          child: InkWell(
                            onTap: () {
                              setState(() {
                                _selectedCourseCode = ca.code;
                              });
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          ca.code,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF94A3B8),
                                            fontFamily: 'monospace',
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          ca.course,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF0F1F3D),
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: ca.statusBgColor,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            ca.statusText,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: ca.statusTextColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      DonutChartWidget(
                                        percentage: ca.percentage,
                                        color: ca.chartColor,
                                        size: 58,
                                      ),
                                      const SizedBox(height: 8),
                                      _buildCountStatsRow(
                                        present: ca.presentCount,
                                        absent: ca.absentCount,
                                        leave: ca.leaveCount,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    ),
  );
  }

  Widget _buildCountStatsRow({
    required int present,
    required int absent,
    required int leave,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildMiniCountChip(
          icon: Icons.check_circle_rounded,
          iconColor: const Color(0xFF16A34A),
          bgColor: const Color(0xFFDCFCE7),
          textColor: const Color(0xFF166534),
          count: present,
          tooltip: 'Present: $present',
        ),
        const SizedBox(width: 3),
        _buildMiniCountChip(
          icon: Icons.cancel_rounded,
          iconColor: const Color(0xFFDC2626),
          bgColor: const Color(0xFFFEE2E2),
          textColor: const Color(0xFF991B1B),
          count: absent,
          tooltip: 'Absent: $absent',
        ),
        const SizedBox(width: 3),
        _buildMiniCountChip(
          icon: Icons.event_busy_rounded,
          iconColor: const Color(0xFFEA580C),
          bgColor: const Color(0xFFFFF7ED),
          textColor: const Color(0xFFEA580C),
          borderColor: const Color(0xFFFED7AA),
          count: leave,
          tooltip: 'Leave: $leave',
        ),
      ],
    );
  }

  Widget _buildMiniCountChip({
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required Color textColor,
    Color? borderColor,
    required int count,
    required String tooltip,
  }) {
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: borderColor ?? bgColor, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 10, color: iconColor),
            const SizedBox(width: 2),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
          ],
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
          _submitted = false;
          _code = '';
          _codeError = '';
          _selectedCourseCode = null;
        });
        _fetchAttendanceData();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? widget.theme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isSelected ? const Color(0xFFF5F0E8) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }
}
