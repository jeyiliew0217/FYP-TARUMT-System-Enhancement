import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:tarumt_portal_1/firebase_options.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/forum_models.dart';
import 'package:tarumt_portal_1/screens/attendance/staff_attendance_screen.dart';
import 'package:tarumt_portal_1/screens/attendance/student_attendance_screen.dart';
import 'package:tarumt_portal_1/screens/forum/forum_create_screen.dart';
import 'package:tarumt_portal_1/screens/forum/forum_detail_screen.dart';
import 'package:tarumt_portal_1/screens/forum/forum_list_screen.dart';
import 'package:tarumt_portal_1/screens/home_screen.dart';
import 'package:tarumt_portal_1/screens/login_screen.dart';
import 'package:tarumt_portal_1/screens/lost_found/lost_found_screen.dart';
import 'package:tarumt_portal_1/screens/timetable_screen.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/device_notification_service.dart';
import 'package:tarumt_portal_1/services/forum_recommendation_service.dart';
import 'package:tarumt_portal_1/services/session_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/widgets/app_bottom_nav.dart';
import 'package:tarumt_portal_1/widgets/app_header.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  } catch (e) {
    debugPrint('Firebase initialization notice: $e');
  }
  // Auto-detect best network host in parallel (USB reverse / Wi-Fi IP / emulator)
  try {
    await ApiService.autoDetectHost().timeout(const Duration(milliseconds: 1500));
  } catch (_) {}

  runApp(const TarumtPortalApp());
}

class TarumtPortalApp extends StatefulWidget {
  const TarumtPortalApp({super.key});

  @override
  State<TarumtPortalApp> createState() => _TarumtPortalAppState();
}

class _TarumtPortalAppState extends State<TarumtPortalApp> {
  AppUser? _currentUser;
  int _currentIndex = 0;
  bool _isLoadingSession = true;

  // Subpage states
  String _forumSubPage = 'list'; // 'list', 'detail', 'create'
  String? _selectedForumPostId;
  String? _selectedCourseCode;
  int? _forumPreviousTabIndex;
  String _forumCategory = 'For You';
  String _forumSearchQuery = '';
  bool _forumShowSavedOnly = false;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final user = await SessionService.loadUserSession();
      if (user != null && mounted) {
        setState(() {
          _currentUser = user;
        });
        DeviceNotificationService().startUserListeners(user);
        ForumRecommendationService().reset(user.id);

        // Always sync latest user profile from live AWS RDS (Liew Je Yi / liewjy-wm23@student.tarc.edu.my)
        ApiService.getUserProfile(user.id).then((freshProfile) {
          if (freshProfile != null && mounted) {
            freshProfile['id'] = (freshProfile['id'] ?? freshProfile['user_id'] ?? user.id).toString();
            if (freshProfile['avatar'] == null || freshProfile['avatar'].toString().trim().isEmpty) {
              freshProfile['avatar'] = user.initials;
            }
            final refreshedUser = AppUser.fromJson(freshProfile);
            if (refreshedUser.id.isNotEmpty) {
              setState(() {
                _currentUser = refreshedUser;
              });
              SessionService.saveUserSession(refreshedUser);
            }
          }
        }).catchError((_) {});
      }
    } catch (e) {
      debugPrint('Error restoring user session: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingSession = false;
        });
      }
    }
  }

  void _onLogin(AppUser user) async {
    setState(() {
      _currentUser = user;
      _currentIndex = 0;
      _forumSubPage = 'list';
      _selectedCourseCode = null;
      _forumPreviousTabIndex = null;
      _forumCategory = 'For You';
      _forumSearchQuery = '';
      _forumShowSavedOnly = false;
    });
    await SessionService.saveUserSession(user);
    DeviceNotificationService().startUserListeners(user);
    ForumRecommendationService().reset(user.id);
  }

  void _onLogout() {
    setState(() {
      _currentUser = null;
      _currentIndex = 0;
    });
    SessionService.clearUserSession();
    DeviceNotificationService().stopUserListeners();
    ForumRecommendationService().reset(null);
  }

  void _onPostCreated([ForumPost? post]) {
    setState(() {
      if (post != null && post.category.isNotEmpty) {
        _forumCategory = post.category;
      }
      _forumSubPage = 'list';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingSession) {
      return MaterialApp(
        title: 'TARUMT',
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFFF8FAFC),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Image.asset(
                      'assets/TARUMT_app_icon.png',
                      errorBuilder: (context, error, stackTrace) => const Icon(
                        Icons.school,
                        size: 48,
                        color: Color(0xFF1E3A8A),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF1E3A8A)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final theme = _currentUser?.isStaff == true
        ? AppThemes.staffTheme
        : AppThemes.studentTheme;

    return MaterialApp(
      title: 'TARUMT',
      debugShowCheckedModeBanner: false,
      theme: AppThemes.getThemeData(theme),
      home: _currentUser == null
          ? LoginScreen(onLogin: _onLogin)
          : Scaffold(
              appBar: AppHeader(
                user: _currentUser!,
                theme: theme,
                onLogout: _onLogout,
              ),
              body: _buildCurrentTab(theme),
              bottomNavigationBar: AppBottomNav(
                currentIndex: _currentIndex,
                onSelectIndex: (index) {
                  setState(() {
                    _currentIndex = index;
                    _forumSubPage = 'list';
                    _selectedForumPostId = null;
                    _forumPreviousTabIndex = null;
                    if (index != 2) {
                      _selectedCourseCode = null;
                    }
                  });
                },
                theme: theme,
              ),
            ),
    );
  }

  Widget _buildCurrentTab(PortalTheme theme) {
    switch (_currentIndex) {
      case 0:
        return HomeScreen(
          user: _currentUser!,
          theme: theme,
          onNavigateTab: (tabIndex) {
            setState(() {
              _currentIndex = tabIndex;
            });
          },
          onSelectForumPost: (postId) {
            setState(() {
              _forumPreviousTabIndex = 0;
              _currentIndex = 3;
              _selectedForumPostId = postId;
              _forumSubPage = 'detail';
            });
          },
          onSelectCourse: (courseCode) {
            setState(() {
              _selectedCourseCode = courseCode;
              _currentIndex = 2;
            });
          },
        );

      case 1:
        return TimetableScreen(
          user: _currentUser!,
          theme: theme,
        );

      case 2:
        return _currentUser!.isStaff
            ? StaffAttendanceScreen(user: _currentUser!, theme: theme)
            : StudentAttendanceScreen(
                user: _currentUser!,
                theme: theme,
                initialSelectedCourseCode: _selectedCourseCode,
              );

      case 3:
        if (_forumSubPage == 'create') {
          return ForumCreateScreen(
            user: _currentUser!,
            theme: theme,
            onCancel: () => setState(() => _forumSubPage = 'list'),
            onPostCreated: _onPostCreated,
          );
        } else if (_forumSubPage == 'detail' && _selectedForumPostId != null) {
          return ForumDetailScreen(
            user: _currentUser!,
            theme: theme,
            postId: _selectedForumPostId!,
            onBack: () {
              setState(() {
                if (_forumPreviousTabIndex != null && _forumPreviousTabIndex != 3) {
                  _currentIndex = _forumPreviousTabIndex!;
                  _forumPreviousTabIndex = null;
                }
                _forumSubPage = 'list';
                _selectedForumPostId = null;
              });
            },
          );
        } else {
          return ForumListScreen(
            user: _currentUser!,
            theme: theme,
            initialCategory: _forumCategory,
            initialSearchQuery: _forumSearchQuery,
            initialShowSavedOnly: _forumShowSavedOnly,
            onCategoryChanged: (cat) => _forumCategory = cat,
            onSearchChanged: (q) => _forumSearchQuery = q,
            onSavedOnlyChanged: (saved) => _forumShowSavedOnly = saved,
            onSelectPost: (id) {
              setState(() {
                _forumPreviousTabIndex = 3;
                _selectedForumPostId = id;
                _forumSubPage = 'detail';
              });
            },
            onCreatePost: () => setState(() => _forumSubPage = 'create'),
          );
        }

      case 4:
        return LostFoundScreen(
          user: _currentUser!,
          theme: theme,
        );

      default:
        return const SizedBox.shrink();
    }
  }
}
