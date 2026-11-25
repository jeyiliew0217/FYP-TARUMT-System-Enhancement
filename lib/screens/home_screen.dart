import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/attendance_models.dart';
import 'package:tarumt_portal_1/models/forum_models.dart';
import 'package:tarumt_portal_1/models/replacement_application.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/replacement_notification_service.dart';
import 'package:tarumt_portal_1/services/timetable_export_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/utils/academic_calendar.dart';
import 'package:tarumt_portal_1/widgets/donut_chart_widget.dart';

class HomeScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;
  final List<ForumPost>? posts;
  final ValueChanged<int> onNavigateTab;
  final ValueChanged<String> onSelectForumPost;
  final ValueChanged<String> onSelectCourse;

  const HomeScreen({
    super.key,
    required this.user,
    required this.theme,
    this.posts,
    required this.onNavigateTab,
    required this.onSelectForumPost,
    required this.onSelectCourse,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, String>> _todayClasses = [];
  List<CourseAttendance> _courses = [];
  List<ForumPost> _topTrending = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.posts != oldWidget.posts && widget.posts != null) {
      final sorted = List<ForumPost>.from(widget.posts!);
      sorted.sort((a, b) {
        final cmp = b.views.compareTo(a.views);
        if (cmp != 0) return cmp;
        return b.likeCount.compareTo(a.likeCount);
      });
      setState(() {
        _topTrending = sorted.take(3).toList();
      });
    }
  }

  (int, int)? _parseSlotRange(String timeSlot) {
    final matches = RegExp(r'(\d{1,2}):(\d{2})').allMatches(timeSlot).toList();
    if (matches.length >= 2) {
      final startH = int.parse(matches[0].group(1)!);
      final startM = int.parse(matches[0].group(2)!);
      final endH = int.parse(matches[1].group(1)!);
      final endM = int.parse(matches[1].group(2)!);
      return (startH * 60 + startM, endH * 60 + endM);
    }
    return null;
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoading = true);
    final now = DateTime.now();
    final dayOfWeek = DateFormat('EEEE').format(now);
    final nowMinutes = now.hour * 60 + now.minute;

    // 1. Fetch today's classes (only classes where class time is not yet over)
    try {
      _todayClasses = [];
      final slotsFuture = widget.user.isStudent
          ? ApiService.getStudentTimetable(studentId: widget.user.id, day: dayOfWeek)
          : ApiService.getStaffTimetable(staffId: widget.user.id, day: dayOfWeek);
      final repsFuture = ApiService.getReplacementRequests(userId: widget.user.id);

      final results = await Future.wait([slotsFuture, repsFuture]);
      List<dynamic> slots = results[0];
      final List<dynamic> repRaw = results[1];

      final todayIsoDate = DateFormat('yyyy-MM-dd').format(now);
      final currentWeek = getCurrentSemesterWeek(now);

      final approvedReps = repRaw
          .map((r) => ReplacementApplication.fromJson(r as Map<String, dynamic>))
          .where((r) => r.status.trim().toLowerCase() == 'approved')
          .toList();

      // Filter out slots that have been replaced today
      slots = slots.where((item) {
        if (item is! Map<String, dynamic>) return false;
        final slotId = item['slot_id']?.toString();
        final timeStr = item['time_slot']?.toString() ?? '';
        final subject = item['subject']?.toString() ?? '';

        final isReplacedToday = approvedReps.any((rep) {
          final repWeek = rep.weekNumber;
          final origDateMatches = rep.origDate == todayIsoDate ||
              rep.origDate.toLowerCase().contains(dayOfWeek.toLowerCase());
          final timeMatches = rep.origTime.trim() == timeStr.trim();
          final slotMatches = (rep.slotId != null && slotId != null && rep.slotId == slotId);
          final subjectMatches = rep.course.toLowerCase().contains(subject.toLowerCase().split(' ').first);

          return (slotMatches || (subjectMatches && timeMatches)) &&
              (repWeek == currentWeek || origDateMatches);
        });
        return !isReplacedToday;
      }).toList();

      // Add approved replacement sessions taking place today
      for (final rep in approvedReps) {
        if (rep.replacementDate == todayIsoDate) {
          slots.add({
            'slot_id': rep.slotId ?? rep.id,
            'time_slot': rep.replacementTime,
            'subject': rep.course,
            'room': rep.venue,
            'lecturer': rep.staffName ?? (widget.user.isStaff ? 'Lecturer (You)' : 'Academic Staff'),
            'type': (rep.classType.isNotEmpty && rep.classType != 'Class' && rep.classType != 'Replacement Class')
                ? rep.classType
                : 'Lecture',
            'course_code': rep.courseCode ?? rep.course.split(' ').first,
            'isReplacement': 'true',
          });
        }
      }

      // Check and notify for ALL classes taking place today (both original and replacement) exactly 2 hours before start!
      ReplacementNotificationService().checkAndNotifyTodayClasses(
        todaySlots: slots,
        user: widget.user,
      );

      if (slots.isNotEmpty) {
        final List<Map<String, dynamic>> remaining = [];

        for (final item in slots) {
          if (item is! Map<String, dynamic>) continue;
          final timeStr = item['time_slot']?.toString() ?? '';
          final range = _parseSlotRange(timeStr);
          if (range == null) continue;

          final startMin = range.$1;
          final endMin = range.$2;

          // Only keep classes if class time has not ended (nowMinutes < endMin)
          if (nowMinutes < endMin) {
            final isOngoing = nowMinutes >= startMin;
            remaining.add({
              'slot': item,
              'startMin': startMin,
              'endMin': endMin,
              'isOngoing': isOngoing,
            });
          }
        }

        // Sort chronologically by startMin
        remaining.sort((a, b) => (a['startMin'] as int).compareTo(b['startMin'] as int));

        _todayClasses = remaining.map((entry) {
          final slot = entry['slot'] as Map<String, dynamic>;
          final isOngoing = entry['isOngoing'] as bool;
          return {
            'subject': slot['subject']?.toString() ?? '',
            'room': slot['room']?.toString() ?? '',
            'time': slot['time_slot']?.toString() ?? '',
            'lecturer': widget.user.isStaff
                ? 'Lecturer (You)'
                : (slot['staff_name']?.toString() ?? slot['lecturer']?.toString() ?? 'Academic Staff'),
            'type': slot['type']?.toString() ?? 'Lecture',
            'course_code': slot['course_code']?.toString() ?? '',
            'isOngoing': isOngoing ? 'true' : 'false',
            'isReplacement': slot['isReplacement'] == 'true' ? 'true' : 'false',
          };
        }).toList();
      }
    } catch (e) {
      debugPrint('Error loading today classes: $e');
    }

    // 2. Fetch course attendance if student
    if (widget.user.isStudent) {
      try {
        final summary = await ApiService.getStudentAttendanceSummary(studentId: widget.user.id);
        if (summary.isNotEmpty) {
          final colors = [
            const Color(0xFF166534),
            const Color(0xFF7C3AED),
            const Color(0xFF0E7490),
            const Color(0xFFC8860A),
          ];

          _courses = summary.asMap().entries.map((entry) {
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
        }
      } catch (e) {
        debugPrint('Error loading attendance summary: $e');
      }
    }

    // 3. Fetch trending forum posts (top 3 most viewed)
    try {
      List<ForumPost> allPosts = [];
      if (widget.posts != null && widget.posts!.isNotEmpty) {
        allPosts = List<ForumPost>.from(widget.posts!);
      } else {
        final postList = await ApiService.getForumPosts(userId: widget.user.id);
        if (postList.isNotEmpty) {
          allPosts = postList
              .map((p) => ForumPost.fromJson(p as Map<String, dynamic>))
              .where((p) => p.status.toLowerCase() != 'hidden' && p.status.toLowerCase() != 'deleted')
              .toList();
        }
      }

      if (allPosts.isNotEmpty) {
        // Sort strictly by views descending, secondary by likes
        allPosts.sort((a, b) {
          final cmp = b.views.compareTo(a.views);
          if (cmp != 0) return cmp;
          return b.likeCount.compareTo(a.likeCount);
        });
        _topTrending = allPosts.take(3).toList();
      } else {
        _topTrending = [];
      }
    } catch (e) {
      debugPrint('Error loading trending posts: $e');
    }

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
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

    final isStaff = widget.user.isStaff;
    final today = DateFormat('EEEE, d MMMM yyyy').format(DateTime.now());
    final firstName = widget.user.name.split(' ').first;

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ─── Welcome Gradient Banner ──────────────────────────────
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    gradient: widget.theme.gradient,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 16,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        today.toUpperCase(),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.6),
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${_getGreeting()}, $firstName 👋',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isStaff
                            ? '${widget.user.faculty} · Faculty Portal'
                            : '${widget.user.faculty} · Student Portal',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // ─── TODAY'S SCHEDULE CARDS ───────────────────────────────
                if (_todayClasses.isNotEmpty) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          if (_todayClasses.any((c) => c['isOngoing'] == 'true')) ...[
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF16A34A),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            _todayClasses.any((c) => c['isOngoing'] == 'true')
                                ? 'HAPPENING NOW'
                                : "TODAY'S CLASSES",
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _todayClasses.any((c) => c['isOngoing'] == 'true')
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFF94A3B8),
                              letterSpacing: 1,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: () => widget.onNavigateTab(1), // Timetable tab
                        child: Text(
                          'Full schedule →',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: widget.theme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  Column(
                    children: _todayClasses.map((item) {
                      final isOngoing = item['isOngoing'] == 'true';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: isOngoing
                              ? const BorderSide(color: Color(0xFF16A34A), width: 2)
                              : const BorderSide(color: Color(0xFFD4C9B4)),
                        ),
                        elevation: isOngoing ? 2 : 0,
                        shadowColor: isOngoing
                            ? const Color(0xFF16A34A).withValues(alpha: 0.25)
                            : null,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: isOngoing
                              ? () {
                                  if (item['course_code']?.isNotEmpty == true) {
                                    widget.onSelectCourse(item['course_code']!);
                                  }
                                  widget.onNavigateTab(2); // Attendance tab
                                }
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: isOngoing
                                        ? const Color(0xFFDCFCE7)
                                        : widget.theme.primaryLight,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    Icons.access_time_rounded,
                                    color: isOngoing
                                        ? const Color(0xFF16A34A)
                                        : widget.theme.primary,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isOngoing
                                                  ? const Color(0xFFDCFCE7)
                                                  : const Color(0xFFEDE6D6),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              item['type']!.toUpperCase(),
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: isOngoing
                                                    ? const Color(0xFF166534)
                                                    : const Color(0xFF0F1F3D),
                                              ),
                                            ),
                                          ),
                                          if (item['isReplacement'] == 'true') ...[
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFFEF3C7),
                                                borderRadius: BorderRadius.circular(4),
                                                border: Border.all(color: const Color(0xFFF59E0B)),
                                              ),
                                              child: const Text(
                                                'REPLACEMENT',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFFB45309),
                                                ),
                                              ),
                                            ),
                                          ],
                                          Text(
                                            TimetableExportService.formatClassTimeRange(item['time']!),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF94A3B8),
                                              fontFamily: 'monospace',
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        item['subject']!,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF0F1F3D),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Room ${item['room']} · ${item['lecturer']}',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isOngoing) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFDCFCE7),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 16,
                                      color: Color(0xFF16A34A),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),
                ],

                // ─── Quick Shortcuts Grid ─────────────────────────────────
                const Text(
                  'QUICK ACCESS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF94A3B8),
                    letterSpacing: 1,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 12),

                LayoutBuilder(
                  builder: (context, constraints) {
                    final crossAxisCount = constraints.maxWidth < 600 ? 2 : 4;
                    return GridView.count(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        _buildShortcutCard(
                          icon: Icons.calendar_today_outlined,
                          title: 'Timetable',
                          subtitle: isStaff ? 'Teaching Schedule' : 'Class Schedule',
                          onTap: () => widget.onNavigateTab(1),
                        ),
                        _buildShortcutCard(
                          icon: Icons.check_circle_outline,
                          title: 'Attendance',
                          subtitle: isStaff ? 'Code Generator' : '6-Digit Check In',
                          onTap: () => widget.onNavigateTab(2),
                        ),
                        _buildShortcutCard(
                          icon: Icons.forum_outlined,
                          title: 'Community',
                          subtitle: 'Campus Discussions',
                          onTap: () => widget.onNavigateTab(3),
                        ),
                        _buildShortcutCard(
                          icon: Icons.find_in_page_outlined,
                          title: 'Lost & Found',
                          subtitle: 'Campus Notices',
                          onTap: () => widget.onNavigateTab(4),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 28),

                // ─── Attendance Overview for Students ──────────────────────
                if (!isStaff && _courses.isNotEmpty) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'COURSE ATTENDANCE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF94A3B8),
                          letterSpacing: 1,
                          fontFamily: 'monospace',
                        ),
                      ),
                      TextButton(
                        onPressed: () => widget.onNavigateTab(2), // Attendance tab
                        child: Text(
                          'View all →',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: widget.theme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  SizedBox(
                    height: 185,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _courses.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, idx) {
                        final ca = _courses[idx];
                        return InkWell(
                          onTap: () {
                            widget.onSelectCourse(ca.code);
                            widget.onNavigateTab(2);
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: 148,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFD4C9B4)),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black12,
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                DonutChartWidget(
                                  percentage: ca.percentage,
                                  color: ca.chartColor,
                                  size: 66,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  ca.code,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F1F3D),
                                    fontFamily: 'monospace',
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  ca.course,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF94A3B8),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 8),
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
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: ca.statusTextColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 28),
                ],

                // ─── Trending in Forum Section ─────────────────────────────
                if (_topTrending.isNotEmpty) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'TRENDING IN FORUM',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF94A3B8),
                          letterSpacing: 1,
                          fontFamily: 'monospace',
                        ),
                      ),
                      TextButton(
                        onPressed: () => widget.onNavigateTab(3), // Forum tab
                        child: Text(
                          'Browse →',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: widget.theme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  Column(
                    children: _topTrending.asMap().entries.map((entry) {
                      final i = entry.key;
                      final post = entry.value;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: const BorderSide(color: Color(0xFFD4C9B4)),
                        ),
                        elevation: 0,
                        child: InkWell(
                          onTap: () => widget.onSelectForumPost(post.id),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: i == 0
                                        ? widget.theme.primaryLight
                                        : const Color(0xFFF0EBE1),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '#${i + 1}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: i == 0
                                          ? widget.theme.primary
                                          : const Color(0xFF94A3B8),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        post.title,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0F1F3D),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        post.anonymous ? 'Anonymous' : post.author,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF94A3B8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.remove_red_eye_outlined,
                                      size: 14,
                                      color: Color(0xFF94A3B8),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${post.views}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShortcutCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFD4C9B4)),
      ),
      elevation: 0,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: widget.theme.primaryLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: widget.theme.primary, size: 20),
              ),
              const Spacer(),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F1F3D),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFF94A3B8),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
