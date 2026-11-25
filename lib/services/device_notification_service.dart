import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/forum_models.dart';
import 'package:tarumt_portal_1/models/lost_found_models.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/firebase_realtime_service.dart';

/// Centralized service to manage high-priority Android OS device notifications
/// (Heads-up pop-up banners and Lock Screen visible notifications)
/// for Forum updates, Lost & Found updates, and Replacement Class alerts.
class DeviceNotificationService {
  static final DeviceNotificationService _instance = DeviceNotificationService._internal();
  factory DeviceNotificationService() => _instance;
  DeviceNotificationService._internal();

  static const MethodChannel _channel =
      MethodChannel('tarc.edu.my.tarumt_portal_1/replacement_notifications');

  // Channels configured on Android
  static const String channelForum = 'forum_alerts';
  static const String channelLostFound = 'lost_found_alerts';
  static const String channelReplacement = 'replacement_class_alerts';

  // Subscriptions
  StreamSubscription<List<ForumNotificationItem>>? _forumSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _forumPostsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _forumCommentsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _chatSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _matchesSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _replacementsSub;

  // Track known and alerted IDs to avoid spamming historical alerts
  final Set<String> _knownForumIds = {};
  final Set<String> _knownPostIds = {};
  final Set<String> _knownCommentIds = {};
  final Set<String> _knownChatIds = {};
  final Map<String, String> _knownMatchStatuses = {};
  final Map<String, String> _knownReplacementStatuses = {};
  final Set<String> _enrolledCourseCodes = {};
  final Set<String> _enrolledSlotIds = {};
  final Set<String> _alertedNotifIds = {};
  bool _isForumInitialSnapshot = true;
  bool _isForumPostsInitialSnapshot = true;
  bool _isForumCommentsInitialSnapshot = true;
  bool _isChatInitialSnapshot = true;
  bool _isMatchesInitialSnapshot = true;
  bool _isReplacementsInitialSnapshot = true;

  AppUser? _activeUser;

  /// Request POST_NOTIFICATIONS permission on Android 13+
  Future<bool> requestNotificationPermission() async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final res = await _channel.invokeMethod<bool>('requestNotificationPermission');
        return res ?? true;
      }
    } catch (e) {
      debugPrint('[DeviceNotificationService] Permission request notice: $e');
    }
    return true;
  }

  /// Fire a high-priority device notification (Heads-up pop-up + Lock screen visible)
  Future<void> showDeviceNotification({
    required int id,
    required String channelId,
    required String channelName,
    String? channelDescription,
    required String title,
    required String body,
    String? bigText,
    String category = 'message',
  }) async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        await _channel.invokeMethod('showDeviceNotification', {
          'id': id,
          'channelId': channelId,
          'channelName': channelName,
          'channelDescription': channelDescription ?? channelName,
          'title': title,
          'body': body,
          'bigText': bigText ?? body,
          'category': category,
        });
        debugPrint('🔔 [DeviceNotificationService] Fired device alert: "$title" on $channelId');
      }
    } catch (e) {
      debugPrint('[DeviceNotificationService] Error showing device notification: $e');
    }
  }

  /// Trigger device lock screen & pop-up notification for Forum activity
  Future<void> showForumNotification({
    required String notifId,
    required String title,
    required String body,
    String? bigText,
  }) async {
    final int numericId = notifId.hashCode.abs() % 100000;
    await showDeviceNotification(
      id: numericId,
      channelId: channelForum,
      channelName: 'Forum Activity & Comments',
      channelDescription: 'High-priority pop-up and lock screen alerts for forum comments, likes, and replies',
      title: title,
      body: body,
      bigText: bigText,
      category: 'social',
    );
  }

  /// Trigger device lock screen & pop-up notification for Lost & Found activity
  Future<void> showLostFoundNotification({
    required String notifId,
    required String title,
    required String body,
    String? bigText,
  }) async {
    final int numericId = notifId.hashCode.abs() % 100000;
    await showDeviceNotification(
      id: numericId,
      channelId: channelLostFound,
      channelName: 'Lost & Found Updates & Messages',
      channelDescription: 'High-priority pop-up and lock screen alerts for lost & found matches, claims, and chat messages',
      title: title,
      body: body,
      bigText: bigText,
      category: 'message',
    );
  }

  /// Trigger device lock screen & pop-up notification for Replacement Class updates
  Future<void> showReplacementNotification({
    required String notifId,
    required String title,
    required String body,
    String? bigText,
  }) async {
    final int numericId = notifId.hashCode.abs() % 100000;
    await showDeviceNotification(
      id: numericId,
      channelId: channelReplacement,
      channelName: 'Replacement Class Alerts',
      channelDescription: 'High-priority pop-up and lock screen alerts for replacement class approvals and reminders',
      title: title,
      body: body,
      bigText: bigText,
      category: 'reminder',
    );
  }

  /// Provide cached student enrolments (courses & slotIds) so replacement listener can match accurately
  void updateStudentEnrolments({Set<String>? courseCodes, Set<String>? slotIds}) {
    if (courseCodes != null) _enrolledCourseCodes.addAll(courseCodes);
    if (slotIds != null) _enrolledSlotIds.addAll(slotIds);
  }

  /// Start background real-time listeners for the logged-in user
  void startUserListeners(AppUser user) {
    if (_activeUser?.id == user.id) return;
    stopUserListeners();
    _activeUser = user;

    _isForumInitialSnapshot = true;
    _isForumPostsInitialSnapshot = true;
    _isForumCommentsInitialSnapshot = true;
    _isChatInitialSnapshot = true;
    _isMatchesInitialSnapshot = true;
    _isReplacementsInitialSnapshot = true;

    requestNotificationPermission();

    // 1. Forum Notifications Listener (Personal: likes, replies to my posts/comments)
    try {
      _forumSub = FirebaseRealtimeService.streamNotifications(user.id).listen((notifs) {
        if (_isForumInitialSnapshot) {
          final twoHoursAgo = DateTime.now().subtract(const Duration(hours: 2));
          for (final n in notifs) {
            _knownForumIds.add(n.id);
            if (!n.isRead && n.senderUserId.trim().toLowerCase() != user.id.trim().toLowerCase()) {
              final itemTime = DateTime.tryParse(n.createdAt);
              if (itemTime != null && itemTime.isAfter(twoHoursAgo)) {
                final notifKey = 'forum_${n.id}';
                if (!_alertedNotifIds.contains(notifKey)) {
                  _alertedNotifIds.add(notifKey);
                  final postTitle = n.postTitle.isNotEmpty ? n.postTitle : 'your post';
                  final title = n.type == 'like'
                      ? '❤️ Like on "$postTitle"'
                      : (n.type == 'reply' ? '💬 Reply on "$postTitle"' : '💬 New Comment on "$postTitle"');
                  final body = n.type == 'like'
                      ? '${n.senderName} liked your forum post.'
                      : '${n.senderName}: ${n.content}';
                  showForumNotification(
                    notifId: n.id,
                    title: title,
                    body: body,
                    bigText: '$body\n\nTap to view in TARUMT Portal.',
                  );
                }
              }
            }
          }
          _isForumInitialSnapshot = false;
          return;
        }

        for (final item in notifs) {
          if (!_knownForumIds.contains(item.id)) {
            _knownForumIds.add(item.id);

            // Only notify if unread and not from current user
            if (!item.isRead &&
                item.senderUserId.trim().toLowerCase() != user.id.trim().toLowerCase()) {
              if (_alertedNotifIds.contains('forum_${item.id}')) continue;
              _alertedNotifIds.add('forum_${item.id}');

              String title;
              String body;
              final postTitle = item.postTitle.isNotEmpty ? item.postTitle : 'your post';

              if (item.type == 'like') {
                title = '❤️ Like on "$postTitle"';
                body = '${item.senderName} liked your forum post.';
              } else if (item.type == 'reply') {
                title = '💬 Reply on "$postTitle"';
                body = '${item.senderName}: ${item.content}';
              } else {
                title = '💬 New Comment on "$postTitle"';
                body = '${item.senderName}: ${item.content}';
              }

              showForumNotification(
                notifId: item.id,
                title: title,
                body: body,
                bigText: '$body\n\nTap to view in TARUMT Portal.',
              );
            }
          }
        }
      }, onError: (err) {
        debugPrint('[DeviceNotificationService] Forum stream notice: $err');
      });
    } catch (e) {
      debugPrint('[DeviceNotificationService] Error initializing forum sub: $e');
    }

    // 2. Real-Time Forum Posts Listener (New posts published by other community members)
    try {
      _forumPostsSub = FirebaseFirestore.instance
          .collection('forum_posts')
          .limit(30)
          .snapshots()
          .listen((snap) {
        if (_isForumPostsInitialSnapshot) {
          for (final doc in snap.docs) {
            _knownPostIds.add(doc.id);
          }
          _isForumPostsInitialSnapshot = false;
          return;
        }

        for (final doc in snap.docs) {
          if (!_knownPostIds.contains(doc.id)) {
            _knownPostIds.add(doc.id);
            final data = doc.data();
            final authorId = (data['user_id'] ?? data['author_id'] ?? '').toString().trim().toUpperCase();
            final currentUserId = user.id.trim().toUpperCase();

            // Notify if created by someone else
            if (authorId.isNotEmpty && authorId != currentUserId) {
              final notifKey = 'new_post_${doc.id}';
              if (_alertedNotifIds.contains(notifKey)) continue;
              _alertedNotifIds.add(notifKey);

              final title = (data['title'] ?? 'New Forum Post').toString();
              final category = (data['category'] ?? 'General').toString();
              final authorName = (data['is_anonymous'] == true)
                  ? 'Anonymous'
                  : (data['author_name'] ?? data['author'] ?? 'A member').toString();
              final content = (data['content'] ?? data['body'] ?? '').toString();

              showForumNotification(
                notifId: notifKey,
                title: '📢 New Forum Post in $category',
                body: '$authorName: "$title"',
                bigText: '"$title"\n\n$content\n\nTap to open TAR UMT Community Forum.',
              );
            }
          }
        }
      }, onError: (err) {
        debugPrint('[DeviceNotificationService] Forum posts stream notice: $err');
      });
    } catch (e) {
      debugPrint('[DeviceNotificationService] Error initializing forum posts sub: $e');
    }

    // 3. Real-Time Forum Comments Listener (New replies/comments in the forum)
    try {
      _forumCommentsSub = FirebaseFirestore.instance
          .collection('forum_comments')
          .limit(50)
          .snapshots()
          .listen((snap) {
        if (_isForumCommentsInitialSnapshot) {
          for (final doc in snap.docs) {
            _knownCommentIds.add(doc.id);
          }
          _isForumCommentsInitialSnapshot = false;
          return;
        }

        for (final doc in snap.docs) {
          if (!_knownCommentIds.contains(doc.id)) {
            _knownCommentIds.add(doc.id);
            final data = doc.data();
            final authorId = (data['user_id'] ?? '').toString().trim().toUpperCase();
            final currentUserId = user.id.trim().toUpperCase();

            // Notify if created by someone else
            if (authorId.isNotEmpty && authorId != currentUserId) {
              final notifKey = 'new_comment_${doc.id}';
              if (_alertedNotifIds.contains(notifKey)) continue;
              _alertedNotifIds.add(notifKey);

              final authorName = (data['is_anonymous'] == true)
                  ? 'Anonymous'
                  : (data['author_name'] ?? 'A member').toString();
              final content = (data['content'] ?? '').toString();
              final parentId = data['parent_id']?.toString();
              final isReply = parentId != null && parentId.isNotEmpty;

              showForumNotification(
                notifId: notifKey,
                title: isReply ? '💬 New Reply on Forum Discussion' : '💬 New Comment on Forum Post',
                body: '$authorName: $content',
                bigText: '$authorName replied:\n"$content"\n\nTap to view in TARUMT Portal.',
              );
            }
          }
        }
      }, onError: (err) {
        debugPrint('[DeviceNotificationService] Forum comments stream notice: $err');
      });
    } catch (e) {
      debugPrint('[DeviceNotificationService] Error initializing forum comments sub: $e');
    }

    // 2. Lost & Found Chat Messages Listener
    try {
      _chatSub = FirebaseFirestore.instance
          .collection('lost_found_chats')
          .limit(25)
          .snapshots()
          .listen((snap) {
        if (_isChatInitialSnapshot) {
          for (final doc in snap.docs) {
            _knownChatIds.add(doc.id);
          }
          _isChatInitialSnapshot = false;
          return;
        }

        for (final doc in snap.docs) {
          if (!_knownChatIds.contains(doc.id)) {
            _knownChatIds.add(doc.id);
            try {
              final msg = LostFoundChatMessage.fromFirestore(doc.data(), doc.id);
              final isFromMe = msg.senderId.trim().toUpperCase() == user.id.trim().toUpperCase() ||
                  msg.senderName.trim().toLowerCase() == user.name.trim().toLowerCase();

              if (!isFromMe) {
                final notifKey = 'lf_chat_${msg.id}';
                if (_alertedNotifIds.contains(notifKey)) continue;
                _alertedNotifIds.add(notifKey);

                final title = '💬 Lost & Found: ${msg.senderName}';
                final body = msg.type == 'image'
                    ? '📷 Sent a photo'
                    : (msg.text.isNotEmpty ? msg.text : 'New message received');

                showLostFoundNotification(
                  notifId: notifKey,
                  title: title,
                  body: body,
                  bigText: '$body\n\nTap to open chat in TARUMT Portal.',
                );
              }
            } catch (_) {}
          }
        }
      }, onError: (err) {
        debugPrint('[DeviceNotificationService] Lost & Found chat stream notice: $err');
      });
    } catch (e) {
      debugPrint('[DeviceNotificationService] Error initializing chat sub: $e');
    }

    // 3. Lost & Found Matches & Status Listener
    try {
      _matchesSub = FirebaseFirestore.instance
          .collection('lost_found_matches')
          .limit(25)
          .snapshots()
          .listen((snap) {
        if (_isMatchesInitialSnapshot) {
          for (final doc in snap.docs) {
            final data = doc.data();
            final status = (data['status'] ?? '').toString();
            _knownMatchStatuses[doc.id] = status;

            // Also ingest sub-collection messages or embedded messages
            final arr = data['messages'] as List<dynamic>?;
            if (arr != null) {
              for (final m in arr) {
                if (m is Map && m['id'] != null) {
                  _knownChatIds.add(m['id'].toString());
                }
              }
            }
          }
          _isMatchesInitialSnapshot = false;
          return;
        }

        for (final doc in snap.docs) {
          final data = doc.data();
          final status = (data['status'] ?? '').toString();
          final prevStatus = _knownMatchStatuses[doc.id];
          _knownMatchStatuses[doc.id] = status;

          // Check if match is relevant to current user
          final founderId = (data['founder_id'] ?? data['founderId'] ?? '').toString().trim().toUpperCase();
          final ownerId = (data['owner_id'] ?? data['ownerId'] ?? '').toString().trim().toUpperCase();
          final currentUserId = user.id.trim().toUpperCase();
          final isParticipant = (founderId == currentUserId || ownerId == currentUserId);

          if (isParticipant && prevStatus != null && prevStatus != status) {
            final notifKey = 'lf_status_${doc.id}_$status';
            if (!_alertedNotifIds.contains(notifKey)) {
              _alertedNotifIds.add(notifKey);

              String title = '🔍 Lost & Found Match Update';
              String body = 'Match status changed to: $status';

              final lower = status.toLowerCase();
              if (lower == 'matched') {
                title = '🤝 Match Confirmed!';
                body = 'Match confirmed! Handover meetup coordination is now active.';
              } else if (lower.contains('claim') || lower.contains('proof')) {
                title = '📸 Handover Proof Submitted';
                body = 'A handover verification photo has been uploaded. Please confirm claim.';
              } else if (lower == 'closed') {
                title = '✅ Item Returned & Closed';
                body = 'The match has been completed and the item is safely returned.';
              }

              showLostFoundNotification(
                notifId: notifKey,
                title: title,
                body: body,
                bigText: '$body\n\nTap to open Lost & Found in TARUMT Portal.',
              );
            }
          }

          // Check for embedded messages
          final arr = data['messages'] as List<dynamic>?;
          if (arr != null) {
            for (final m in arr) {
              if (m is Map) {
                final mid = m['id']?.toString() ?? '';
                if (mid.isNotEmpty && !_knownChatIds.contains(mid)) {
                  _knownChatIds.add(mid);
                  final sId = (m['sender_id'] ?? m['senderId'] ?? '').toString().trim().toUpperCase();
                  final sName = (m['sender_name'] ?? m['senderName'] ?? 'Someone').toString();
                  final mText = (m['text'] ?? '').toString();
                  final mType = (m['type'] ?? 'text').toString();

                  if (sId != currentUserId && isParticipant) {
                    final notifKey = 'lf_chat_$mid';
                    if (!_alertedNotifIds.contains(notifKey)) {
                      _alertedNotifIds.add(notifKey);
                      final title = '💬 Lost & Found: $sName';
                      final body = mType == 'image' ? '📷 Sent a photo' : mText;
                      showLostFoundNotification(
                        notifId: notifKey,
                        title: title,
                        body: body,
                        bigText: '$body\n\nTap to open chat in TARUMT Portal.',
                      );
                    }
                  }
                }
              }
            }
          }
        }
      }, onError: (err) {
        debugPrint('[DeviceNotificationService] Lost & Found matches stream notice: $err');
      });
    } catch (e) {
      debugPrint('[DeviceNotificationService] Error initializing matches sub: $e');
    }

    // 4. Replacement Class Requests Listener (Real-time alert when staff replacement is approved by admin)
    try {
      if (user.isStudent) {
        ApiService.getStudentTimetable(studentId: user.id).then((tt) {
          for (final raw in tt) {
            if (raw is Map<String, dynamic>) {
              final cc = (raw['course_code'] ?? '').toString().trim().toUpperCase();
              final sid = (raw['slot_id'] ?? '').toString().trim().toUpperCase();
              final subj = (raw['subject'] ?? '').toString().split(' ').first.trim().toUpperCase();
              if (cc.isNotEmpty) _enrolledCourseCodes.add(cc);
              if (subj.isNotEmpty) _enrolledCourseCodes.add(subj);
              if (sid.isNotEmpty) _enrolledSlotIds.add(sid);
            }
          }
        }).catchError((e) {
          debugPrint('[DeviceNotificationService] Enrolment fetch notice: $e');
        });
      }

      _replacementsSub = FirebaseFirestore.instance
          .collection('replacement_class_requests')
          .snapshots()
          .listen((snap) async {
        if (_isReplacementsInitialSnapshot) {
          for (final doc in snap.docs) {
            final data = doc.data();
            final reqId = (data['request_id'] ?? doc.id).toString();
            final status = (data['status'] ?? '').toString().trim().toLowerCase();
            _knownReplacementStatuses[reqId] = status;
          }
          _isReplacementsInitialSnapshot = false;
          return;
        }

        for (final doc in snap.docs) {
          final data = doc.data();
          final reqId = (data['request_id'] ?? doc.id).toString();
          final status = (data['status'] ?? '').toString().trim().toLowerCase();
          final prevStatus = _knownReplacementStatuses[reqId];
          _knownReplacementStatuses[reqId] = status;

          final isNowApproved = status == 'approved';
          final wasNotApproved = prevStatus == null || prevStatus != 'approved';

          if (isNowApproved && wasNotApproved) {
            final reqSlotId = (data['slot_id'] ?? '').toString().trim().toUpperCase();
            final rawCourse = (data['course_code'] ?? data['course'] ?? '').toString().trim().toUpperCase();
            final reqCourseCode = rawCourse.split(' ').first;
            final staffId = (data['user_id'] ?? data['staff_user_id'] ?? '').toString().trim().toUpperCase();
            final currentUserId = user.id.trim().toUpperCase();

            bool isUserInvolved = false;
            if (user.isStudent) {
              if (reqSlotId.isNotEmpty && _enrolledSlotIds.contains(reqSlotId)) {
                isUserInvolved = true;
              } else if (reqCourseCode.isNotEmpty && _enrolledCourseCodes.contains(reqCourseCode)) {
                isUserInvolved = true;
              } else if (_enrolledCourseCodes.isEmpty && _enrolledSlotIds.isEmpty) {
                // If enrolments are still loading, notify student so they do not miss important class change
                isUserInvolved = true;
              }
            } else if (user.isStaff) {
              if (staffId == currentUserId || staffId.isEmpty) {
                isUserInvolved = true;
              }
            }

            if (isUserInvolved) {
              final notifKey = 'rep_approved_$reqId';
              if (!_alertedNotifIds.contains(notifKey)) {
                _alertedNotifIds.add(notifKey);

                String courseName = (data['course_name'] ?? data['course'] ?? '').toString().trim();
                String classType = (data['class_type'] ?? '').toString().trim();
                String repDate = (data['replacement_date'] ?? data['date'] ?? '').toString().trim();
                String repTime = (data['replacement_time'] ?? data['time'] ?? '').toString().trim();
                String venue = (data['venue'] ?? data['room'] ?? '').toString().trim();

                // If Firestore document lacks details (e.g. approved via admin portal that only patched status),
                // query the MySQL API to retrieve the full replacement record!
                if (repDate.isEmpty || repTime.isEmpty || venue.isEmpty || courseName.isEmpty || courseName == reqCourseCode) {
                  try {
                    final detail = await ApiService.getReplacementRequestDetail(reqId);
                    if (detail != null) {
                      if (repDate.isEmpty) repDate = (detail['replacement_date'] ?? '').toString().trim();
                      if (repTime.isEmpty) repTime = (detail['replacement_time'] ?? '').toString().trim();
                      if (venue.isEmpty) venue = (detail['venue'] ?? '').toString().trim();
                      if (courseName.isEmpty || courseName == reqCourseCode) {
                        courseName = (detail['course_name'] ?? detail['course'] ?? '').toString().trim();
                      }
                      if (classType.isEmpty || classType == 'Class') {
                        classType = (detail['class_type'] ?? '').toString().trim();
                      }

                      // Auto-repair Firestore document so subsequent reads have full fields
                      FirebaseFirestore.instance
                          .collection('replacement_class_requests')
                          .doc(reqId)
                          .set({
                        'replacement_date': repDate,
                        'replacement_time': repTime,
                        'venue': venue,
                        'course_name': courseName,
                        'class_type': classType,
                      }, SetOptions(merge: true)).catchError((_) {});
                    }
                  } catch (e) {
                    debugPrint('[DeviceNotificationService] Enrichment error: $e');
                  }
                }

                // If courseName is still empty or equal to code, resolve from course catalog
                if (courseName.isEmpty || courseName.toUpperCase() == reqCourseCode) {
                  const courseCatalog = {
                    'AACS3013': 'Database Engineering',
                    'AACS3064': 'Mobile Application Development',
                    'AACS3073': 'Cloud Computing & Architecture',
                    'AACS3083': 'Software Project Management',
                    'AAMS2023': 'Operations Research & Optimization',
                    'BACS3013': 'Database Engineering',
                  };
                  courseName = courseCatalog[reqCourseCode] ?? '';
                }

                final displayCourse = (courseName.isNotEmpty && courseName.toUpperCase() != reqCourseCode)
                    ? '$reqCourseCode - $courseName'
                    : reqCourseCode;
                final displayType = (classType.isNotEmpty && classType.toLowerCase() != 'class') ? ' ($classType)' : '';

                final title = user.isStudent
                    ? '📢 Replacement Class Approved: $reqCourseCode$displayType'
                    : '✅ Replacement Application Approved: $reqCourseCode';
                final body = user.isStudent
                    ? 'Replacement class scheduled on $repDate at $repTime ($venue).'
                    : 'Your replacement request for $reqCourseCode has been approved by admin.';

                final bigText = user.isStudent
                    ? 'The staff replacement class application has been approved by admin.\n\n'
                      'Course: $displayCourse$displayType\n'
                      'Date: $repDate\n'
                      'Time: $repTime\n'
                      'Venue: $venue\n\n'
                      'Tap to view your updated timetable.'
                    : 'Your replacement class request has been approved by admin.\n\n'
                      'Course: $displayCourse$displayType\n'
                      'Date: $repDate\n'
                      'Time: $repTime\n'
                      'Venue: $venue';

                showReplacementNotification(
                  notifId: notifKey,
                  title: title,
                  body: body,
                  bigText: bigText,
                );
              }
            }
          }
        }
      }, onError: (err) {
        debugPrint('[DeviceNotificationService] Replacement stream notice: $err');
      });
    } catch (e) {
      debugPrint('[DeviceNotificationService] Error initializing replacement sub: $e');
    }

    debugPrint('🚀 [DeviceNotificationService] Device notification listeners started for ${user.id} (${user.name})');
  }

  /// Stop all listeners and reset state on user logout
  void stopUserListeners() {
    _forumSub?.cancel();
    _forumSub = null;
    _forumPostsSub?.cancel();
    _forumPostsSub = null;
    _forumCommentsSub?.cancel();
    _forumCommentsSub = null;
    _chatSub?.cancel();
    _chatSub = null;
    _matchesSub?.cancel();
    _matchesSub = null;
    _replacementsSub?.cancel();
    _replacementsSub = null;
    _activeUser = null;
    _knownForumIds.clear();
    _knownPostIds.clear();
    _knownCommentIds.clear();
    _knownChatIds.clear();
    _knownMatchStatuses.clear();
    _knownReplacementStatuses.clear();
    _enrolledCourseCodes.clear();
    _enrolledSlotIds.clear();
    _alertedNotifIds.clear();
    debugPrint('🛑 [DeviceNotificationService] Device notification listeners stopped.');
  }
}

