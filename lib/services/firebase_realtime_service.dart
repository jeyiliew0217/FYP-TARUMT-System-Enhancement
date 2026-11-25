import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:tarumt_portal_1/models/forum_models.dart';
import 'package:tarumt_portal_1/models/leave_application.dart';
import 'package:tarumt_portal_1/models/lost_found_models.dart';
import 'package:tarumt_portal_1/models/replacement_application.dart';
import 'package:tarumt_portal_1/services/api_service.dart';

/// FirebaseRealtimeService provides real-time Cloud Firestore streams and
/// write operations for:
/// 1. Forum Posts (`forum_posts`)
/// 2. Forum Comments (`forum_comments`)
/// 3. Forum Notifications (`forum_notifications`)
/// 4. Replacement Class Requests (`replacement_class_requests`)
/// 5. Leave Applications (`leave_applications`)
///
/// Features:
/// - Real-time auto-detection of new posts, replies, and replacement requests.
/// - Immediate removal of posts/comments marked as 'hidden' or 'deleted' without refresh.
/// - Live status updates for leave application & replacement class approval/rejection.
/// - Dual synchronization with MySQL database for reporting and consistency.
class FirebaseRealtimeService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final Set<String> _localReadNotifIds = {};

  // =========================================================================
  // 1. FORUM POSTS (Real-time Stream & Mutations)
  // =========================================================================

  /// Stream active forum posts in real time.
  /// Automatically filters out any posts marked as 'hidden' or 'deleted'.
  static Stream<List<ForumPost>> streamForumPosts({
    String? category,
    String? userId,
  }) {
    // Order by FieldPath.documentId descending so newest posts (e.g. F000000074) are always first!
    Query query = _firestore
        .collection('forum_posts')
        .orderBy(FieldPath.documentId, descending: true)
        .limit(100);

    return query.snapshots().map((snapshot) {
      final posts = <ForumPost>[];

      for (final doc in snapshot.docs) {
        // Auto-cleanup obsolete timestamp fallback posts (e.g. F1795240947888) from Firestore
        if (RegExp(r'^F\d{10,}$').hasMatch(doc.id)) {
          _firestore.collection('forum_posts').doc(doc.id).delete().catchError((_) {});
          continue;
        }

        final data = doc.data() as Map<String, dynamic>? ?? {};
        final status = (data['status']?.toString() ?? 'active').toLowerCase();

        // 1. REAL-TIME FILTER: If marked as 'hidden' or 'deleted', immediately skip!
        if (status == 'hidden' || status == 'deleted') {
          continue;
        }

        // 2. Category Filter (if specified and not 'For You')
        final postCategory = data['category']?.toString() ?? '';
        if (category != null && category.isNotEmpty && category != 'For You') {
          if (!postCategory.toLowerCase().contains(category.toLowerCase())) {
            continue;
          }
        }

        // Ensure post_id and id exist
        data['post_id'] = data['post_id'] ?? data['id'] ?? doc.id;
        data['id'] = data['post_id'];

        try {
          posts.add(ForumPost.fromJson(data));
        } catch (e) {
          debugPrint('Error parsing Firestore ForumPost (${doc.id}): $e');
        }
      }

      // Sort by created_at descending (newest first)
      posts.sort((a, b) => b.date.compareTo(a.date));
      return posts;
    });
  }

  /// Create a new forum post in Firestore (with dual sync to MySQL).
  static Future<String?> createForumPost({
    required String userId,
    required String title,
    required String content,
    required String authorName,
    required String category,
    List<String>? images,
    bool isAnonymous = false,
  }) async {
    // 1. Call MySQL API for AI moderation & relational storage
    Map<String, dynamic>? mysqlRes;
    try {
      mysqlRes = await ApiService.createForumPost(
        userId: userId,
        title: title,
        content: content,
        authorName: authorName,
        category: category,
        images: images,
        isAnonymous: isAnonymous,
      );
      if (mysqlRes != null && mysqlRes['code'] == 'CONTENT_VIOLATION') {
        return null;
      }
    } catch (e) {
      debugPrint('MySQL forum post creation warning: $e');
    }

    final postId = mysqlRes?['post_id']?.toString();
    if (postId == null || postId.isEmpty || !RegExp(r'^F\d{5,9}$').hasMatch(postId)) {
      debugPrint('MySQL failed to return a valid post_id, skipping Firestore write.');
      return null;
    }
    final nowIso = DateTime.now().toString().substring(0, 19);

    final postDoc = <String, dynamic>{
      'id': postId,
      'post_id': postId,
      'user_id': userId,
      'title': title,
      'content': content,
      'author_name': isAnonymous ? 'Anonymous' : authorName,
      'category': category,
      'status': 'active', // Real-time visible
      'is_anonymous': isAnonymous,
      'comments_count': 0,
      'views': 0,
      'likes': 0,
      'images': images ?? [],
      'has_images': (images != null && images.isNotEmpty),
      'image_url': (images != null && images.isNotEmpty) ? images.first : null,
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    // 2. Write to Firestore - triggers real-time stream on all connected devices
    try {
      await _firestore.collection('forum_posts').doc(postId).set(postDoc);
    } catch (e) {
      debugPrint('Firestore forum post creation error: $e');
    }

    return postId;
  }

  /// Update post status in Firestore (e.g. set to 'hidden' to vanish in real time)
  static Future<void> updatePostStatus({
    required String postId,
    required String status,
  }) async {
    try {
      await _firestore.collection('forum_posts').doc(postId).update({
        'status': status,
        'updated_at': DateTime.now().toString().substring(0, 19),
      });
    } catch (e) {
      debugPrint('Firestore updatePostStatus error: $e');
    }
  }

  /// Synchronize existing posts from MySQL into Firestore collection 'forum_posts'
  static Future<void> syncForumPostsToFirestore(List<ForumPost> posts) async {
    for (final post in posts) {
      // Do not re-sync hidden or deleted posts back as active
      if (post.status == 'hidden' || post.status == 'deleted') {
        continue;
      }
      try {
        await _firestore.collection('forum_posts').doc(post.id).set(post.toJson(), SetOptions(merge: true));
      } catch (e) {
        debugPrint('Firestore syncForumPosts error: $e');
      }
    }
  }

  // =========================================================================
  // 2. FORUM COMMENTS (Real-time Stream & Mutations)
  // =========================================================================

  // Notification Static Memory Cache for Frame-0 Instant Render
  static final Map<String, List<ForumNotificationItem>> _cachedNotificationsByUser = {};
  static List<ForumNotificationItem> getCachedNotifications(String userId) =>
      _cachedNotificationsByUser[userId] ?? const [];

  /// Stream comments for a specific post in real time.
  /// Comments hidden or deleted by admin or author immediately disappear without refresh.
  static Stream<List<ForumComment>> streamForumComments(String postId) {
    return _firestore
        .collection('forum_comments')
        .where('post_id', isEqualTo: postId)
        .limit(50)
        .snapshots()
        .map((snapshot) {
      final List<ForumComment> comments = [];

      for (final doc in snapshot.docs) {
        // Auto-cleanup obsolete timestamp fallback posts (e.g. F1795240947888) from Firestore
        if (RegExp(r'^F\d{10,}$').hasMatch(doc.id)) {
          _firestore.collection('forum_posts').doc(doc.id).delete().catchError((_) {});
          continue;
        }

        final data = doc.data() as Map<String, dynamic>? ?? {};
        final status = (data['status']?.toString() ?? 'active').toLowerCase();

        // Skip hidden or deleted comments
        if (status == 'hidden' || status == 'deleted') {
          continue;
        }

        // Clean up orphaned millisecond document (e.g. C1795339438617) if present
        if (doc.id.length > 10 && doc.id.startsWith('C17')) {
          doc.reference.delete().catchError((_) {});
          continue;
        }

        final cPostId = data['post_id']?.toString() ?? data['postId']?.toString() ?? '';
        if (cPostId != postId) {
          continue;
        }

        data['comment_id'] = data['comment_id'] ?? data['commentId'] ?? data['id'] ?? doc.id;
        data['id'] = data['comment_id'];
        data['post_id'] = cPostId;

        try {
          final comment = ForumComment.fromJson(data);
          comments.add(comment);
        } catch (e) {
          debugPrint('Error parsing Firestore ForumComment (${doc.id}): $e');
        }
      }

      // Sort new to previous based on current date time (newest first)
      comments.sort((a, b) {
        final dtA = DateTime.tryParse(a.date.replaceAll(' ', 'T')) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final dtB = DateTime.tryParse(b.date.replaceAll(' ', 'T')) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final cmp = dtB.compareTo(dtA);
        if (cmp != 0) return cmp;
        return b.id.compareTo(a.id);
      });
      return comments;
    });
  }

  /// Add a new forum comment in Firestore & increment post comment count
  static Future<String?> addForumComment({
    required String postId,
    required String userId,
    required String content,
    required String authorName,
    String? parentId,
    bool isAnonymous = false,
    List<String>? images,
    String? postAuthorId,
    String? postTitle,
  }) async {
    // Use the exact provided userId
    final resolvedUserId = userId.trim().isNotEmpty
        ? userId.trim()
        : (FirebaseAuth.instance.currentUser?.email?.split('@').first.toUpperCase() ?? '');

    // 1. Dual sync to MySQL
    Map<String, dynamic>? mysqlRes;
    try {
      mysqlRes = await ApiService.addForumComment(
        postId: postId,
        userId: resolvedUserId,
        content: content,
        authorName: authorName,
        parentId: parentId,
        isAnonymous: isAnonymous,
        images: images,
      );
      if (mysqlRes != null && mysqlRes['code'] == 'CONTENT_VIOLATION') {
        return null;
      }
    } catch (e) {
      debugPrint('MySQL forum comment warning: $e');
    }

    if (mysqlRes == null || mysqlRes['status'] != 'success' || mysqlRes['comment_id'] == null) {
      debugPrint('MySQL failed to create comment: $mysqlRes. Skipping Firestore write to prevent desync.');
      return null;
    }

    final commentId = mysqlRes['comment_id'].toString();
    final nowIso = DateTime.now().toString().substring(0, 19);

    final commentDoc = <String, dynamic>{
      'id': commentId,
      'comment_id': commentId,
      'post_id': postId,
      'parent_id': parentId,
      'user_id': resolvedUserId,
      'author_name': isAnonymous ? 'Anonymous' : authorName,
      'content': content,
      'status': 'active',
      'is_anonymous': isAnonymous,
      'images': images ?? [],
      'created_at': nowIso,
    };

    // 2. Write comment to Firestore & increment count on post doc
    try {
      await _firestore.collection('forum_comments').doc(commentId).set(commentDoc, SetOptions(merge: true));
      await _firestore.collection('forum_posts').doc(postId).set({
        'comments_count': FieldValue.increment(1),
        'updated_at': nowIso,
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Firestore addForumComment error: $e');
    }

    // 3. Create real-time notification for post author (if not self-comment)
    String? targetAuthor = postAuthorId;
    String? title = postTitle;

    if (targetAuthor == null || targetAuthor.isEmpty || title == null || title.isEmpty) {
      try {
        final pDoc = await _firestore.collection('forum_posts').doc(postId).get();
        if (pDoc.exists && pDoc.data() != null) {
          final pData = pDoc.data()!;
          targetAuthor ??= pData['user_id']?.toString() ?? pData['author_id']?.toString();
          title ??= pData['title']?.toString();
        }
      } catch (_) {}

      if (targetAuthor == null || targetAuthor.isEmpty || title == null || title.isEmpty) {
        try {
          final mysqlDetail = await ApiService.getForumPostDetail(postId, silent: true);
          if (mysqlDetail != null) {
            targetAuthor ??= mysqlDetail['user_id']?.toString();
            title ??= mysqlDetail['title']?.toString();
          }
        } catch (_) {}
      }
    }

    final cleanSender = userId.replaceAll('student_', '').trim().toLowerCase();
    final cleanTarget = (targetAuthor ?? '').replaceAll('student_', '').trim().toLowerCase();

    // If this is a sub-reply to a parent comment, notify the parent comment's author
    if (parentId != null && parentId.isNotEmpty) {
      try {
        final pDoc = await _firestore.collection('forum_comments').doc(parentId).get();
        if (pDoc.exists && pDoc.data() != null) {
          final pAuthor = (pDoc.data()!['user_id'] ?? '').toString();
          final cleanParentAuthor = pAuthor.replaceAll('student_', '').trim().toLowerCase();
          if (cleanParentAuthor.isNotEmpty && cleanParentAuthor != cleanSender) {
            await notifyInteraction(
              notificationId: 'NR_$commentId',
              targetUserId: pAuthor,
              senderUserId: userId,
              senderName: isAnonymous ? 'Anonymous' : authorName,
              postId: postId,
              postTitle: (title != null && title.isNotEmpty) ? title : 'Your comment',
              type: 'reply',
              content: content.isNotEmpty ? content : (images != null && images.isNotEmpty ? '📷 Sent ${images.length} photos' : ''),
            );
          }
        }
      } catch (_) {}
    }

    if (cleanTarget.isNotEmpty && cleanTarget != cleanSender) {
      await notifyInteraction(
        notificationId: 'NC_$commentId',
        targetUserId: targetAuthor!,
        senderUserId: userId,
        senderName: isAnonymous ? 'Anonymous' : authorName,
        postId: postId,
        postTitle: (title != null && title.isNotEmpty) ? title : 'Your forum post',
        type: 'comment',
        content: content.isNotEmpty ? content : (images != null && images.isNotEmpty ? '📷 Sent ${images.length} photos' : ''),
      );
    }

    return commentId;
  }

  /// Update comment status in Firestore (e.g. set to 'deleted' or 'hidden')
  static Future<void> updateCommentStatus({
    required String commentId,
    required String status,
    String? postId,
    String? userId,
  }) async {
    final nowIso = DateTime.now().toString().substring(0, 19);
    try {
      await _firestore.collection('forum_comments').doc(commentId).update({
        'status': status,
        'updated_at': nowIso,
      });
      if ((status == 'deleted' || status == 'hidden') && postId != null && postId.isNotEmpty) {
        await _firestore.collection('forum_posts').doc(postId).set({
          'comments_count': FieldValue.increment(-1),
          'updated_at': nowIso,
        }, SetOptions(merge: true));
      }
    } catch (e) {
      debugPrint('Firestore updateCommentStatus error: $e');
    }

    // Sync to MySQL
    if (userId != null && (status == 'deleted' || status == 'hidden')) {
      try {
        await ApiService.deleteForumComment(commentId: commentId, userId: userId);
      } catch (e) {
        debugPrint('MySQL deleteForumComment warning: $e');
      }
    }
  }

  // =========================================================================
  // 3. FORUM NOTIFICATIONS (Real-time Stream & Interaction Feed)
  // =========================================================================

  /// Stream notifications for a specific user in real time.
  /// Combines direct Firestore real-time push streams with MySQL persistence.
  static Stream<List<ForumNotificationItem>> streamNotifications(String userId) {
    if (userId.isEmpty) return const Stream.empty();

    late StreamController<List<ForumNotificationItem>> controller;
    StreamSubscription? subFirestoreNotifs;
    StreamSubscription? subUserState;
    StreamSubscription? subComments;
    StreamSubscription? subPosts;
    Timer? pollTimer;

    final cleanUpper = userId.replaceAll('student_', '').trim().toUpperCase();
    final cleanLower = userId.replaceAll('student_', '').trim().toLowerCase();
    final rawUser = userId.trim();

    final Map<String, ForumNotificationItem> memoryNotifs = {};
    final Map<String, String> myPostTitles = {};
    final List<Map<String, dynamic>> rawCommentsBuffer = [];
    final Set<String> firestoreReadIds = {};
    String lastEmittedSig = '';

    String buildNotifDedupKey(ForumNotificationItem n) {
      final type = n.type.trim().toLowerCase();
      String titleNorm = n.postTitle.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase().trim();
      if (titleNorm.isEmpty || titleNorm == 'forumpost' || titleNorm == 'yourforumpost' || titleNorm == 'yourcomment') {
        titleNorm = n.postId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase().trim();
      }
      final sName = n.senderName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase().trim();
      final sUid = n.senderUserId.replaceAll('student_', '').replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase().trim();
      final sender = (sName.isNotEmpty && sName != 'someone' && sName != 'user') ? sName : sUid;

      // Normalize content: remove camera emoji, extra whitespace, lowercased
      final content = n.content.replaceAll('📷', '').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
      if (type == 'like') {
        return 'like|$titleNorm|$sender';
      }
      return 'comment|$titleNorm|$sender|$content';
    }

    void emitMerged() {
      if (controller.isClosed) return;
      final allItems = memoryNotifs.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      // Strict content-signature deduplication so identical notifications from Firestore & MySQL never display twice
      final List<ForumNotificationItem> deduped = [];
      final Map<String, int> seenKeys = {};

      for (final item in allItems) {
        final key = buildNotifDedupKey(item);
        if (!seenKeys.containsKey(key)) {
          seenKeys[key] = deduped.length;
          deduped.add(item);
        } else {
          final existingIdx = seenKeys[key]!;
          final existing = deduped[existingIdx];
          final mergedRead = existing.isRead || item.isRead || _localReadNotifIds.contains(item.id) || firestoreReadIds.contains(item.id);
          // Prefer deterministic NC_ / NL_ IDs over random timestamp IDs
          final preferNew = (item.id.startsWith('NC_') || item.id.startsWith('NL_')) &&
              !(existing.id.startsWith('NC_') || existing.id.startsWith('NL_'));
          final chosen = preferNew ? item : existing;
          final bestTitle = (item.postTitle.isNotEmpty && item.postTitle != 'Forum Post' && item.postTitle != 'Your forum post')
              ? item.postTitle
              : (existing.postTitle.isNotEmpty && existing.postTitle != 'Forum Post' ? existing.postTitle : chosen.postTitle);
          final bestSender = (item.senderName.isNotEmpty && item.senderName != 'Someone')
              ? item.senderName
              : (existing.senderName.isNotEmpty && existing.senderName != 'Someone' ? existing.senderName : chosen.senderName);
          final bestCreated = item.createdAt.compareTo(existing.createdAt) > 0 ? item.createdAt : existing.createdAt;

          deduped[existingIdx] = ForumNotificationItem(
            id: chosen.id,
            targetUserId: chosen.targetUserId,
            senderUserId: chosen.senderUserId,
            senderName: bestSender,
            postId: chosen.postId,
            postTitle: bestTitle,
            type: chosen.type,
            content: chosen.content,
            isRead: mergedRead,
            createdAt: bestCreated,
          );
        }
      }

      final newSig = deduped.map((n) => '${n.id}:${n.isRead}').join(',');
      if (newSig != lastEmittedSig || !_cachedNotificationsByUser.containsKey(userId)) {
        lastEmittedSig = newSig;
        _cachedNotificationsByUser[userId] = deduped;
        controller.add(deduped);
      }
    }

    void synthesizeCommentNotifications() {
      if (myPostTitles.isEmpty || rawCommentsBuffer.isEmpty) return;
      bool addedAny = false;
      for (final cData in rawCommentsBuffer) {
        final cStatus = (cData['status'] ?? 'active').toString().toLowerCase();
        if (cStatus == 'deleted' || cStatus == 'hidden') continue;
        final postId = (cData['post_id'] ?? '').toString().trim();
        if (!myPostTitles.containsKey(postId)) continue;

        final commenterId = (cData['user_id'] ?? '').toString().trim();
        final cleanCommenter = commenterId.replaceAll('student_', '').toLowerCase();
        if (cleanCommenter.isEmpty || cleanCommenter == cleanLower) continue;

        final commentId = (cData['comment_id'] ?? cData['id'] ?? '').toString().trim();
        if (commentId.isEmpty) continue;

        final notifId = 'NC_$commentId';
        final isAnon = cData['is_anonymous'] == true || cData['is_anonymous'] == 1 || cData['is_anonymous'] == '1';
        final senderName = isAnon
            ? 'Anonymous'
            : ((cData['author_name'] ?? commenterId).toString().trim().isNotEmpty
                ? (cData['author_name'] ?? commenterId).toString().trim()
                : commenterId);
        final rawContent = (cData['content'] ?? '').toString().trim();
        final content = rawContent.isNotEmpty ? rawContent : '📷 Sent 1 photos';
        final createdAt = (cData['created_at'] ?? '').toString().trim();
        final isRead = _localReadNotifIds.contains(notifId) ||
            firestoreReadIds.contains(notifId) ||
            (memoryNotifs[notifId]?.isRead ?? false);

        memoryNotifs[notifId] = ForumNotificationItem(
          id: notifId,
          targetUserId: cleanLower,
          senderUserId: commenterId,
          senderName: senderName,
          postId: postId,
          postTitle: myPostTitles[postId] ?? 'Forum Post',
          type: 'comment',
          content: content,
          isRead: isRead,
          createdAt: createdAt,
        );
        addedAny = true;
      }
      if (addedAny) emitMerged();
    }

    Future<void> fetchMySQL() async {
      try {
        final mysqlList = await ApiService.getForumNotifications(userId);
        for (final item in mysqlList) {
          final isRead = item.isRead || _localReadNotifIds.contains(item.id) || firestoreReadIds.contains(item.id);
          final updatedItem = ForumNotificationItem(
            id: item.id,
            targetUserId: item.targetUserId,
            senderUserId: item.senderUserId,
            senderName: item.senderName,
            postId: item.postId,
            postTitle: item.postTitle,
            type: item.type,
            content: item.content,
            isRead: isRead,
            createdAt: item.createdAt,
          );
          if (!memoryNotifs.containsKey(item.id)) {
            memoryNotifs[item.id] = updatedItem;
          } else {
            if (isRead && !memoryNotifs[item.id]!.isRead) {
              memoryNotifs[item.id] = updatedItem;
            }
          }
        }
        emitMerged();
      } catch (e) {
        debugPrint('fetchMySQL notifications error: $e');
      }
    }

    controller = StreamController<List<ForumNotificationItem>>.broadcast(
      onListen: () {
        // Frame-0 memory cache emit
        if (_cachedNotificationsByUser.containsKey(userId)) {
          final cached = _cachedNotificationsByUser[userId]!;
          for (final c in cached) {
            memoryNotifs[c.id] = c;
          }
          lastEmittedSig = cached.map((n) => '${n.id}:${n.isRead}').join(',');
          controller.add(cached);
        }

        final targetList = {cleanUpper, cleanLower, rawUser, userId}
            .where((s) => s.isNotEmpty)
            .take(10)
            .toList();

        // 1. PRIMARY SOURCE: Real-time Firestore notifications stream (case-insensitive scoped query)
        try {
          subFirestoreNotifs = _firestore
              .collection('forum_notifications')
              .where('target_user_id', whereIn: targetList)
              .limit(25)
              .snapshots()
              .listen((snap) {
            for (final doc in snap.docs) {
              final data = doc.data();
              final target = (data['target_user_id'] ?? data['targetUserId'] ?? '').toString().trim().toLowerCase();
              final notifId = doc.id;
              final isReadDoc = data['is_read'] == true || data['is_read'] == 1 || data['is_read'] == '1';
              final isRead = isReadDoc || _localReadNotifIds.contains(notifId) || firestoreReadIds.contains(notifId);

              final pId = (data['post_id'] ?? data['postId'] ?? '').toString();
              final pTitle = (data['post_title'] ?? data['postTitle'] ?? data['title'] ?? 'Forum Post').toString();
              final sName = (data['sender_name'] ?? data['senderName'] ?? data['author_name'] ?? 'Someone').toString();
              final sUid = (data['sender_user_id'] ?? data['senderUserId'] ?? data['user_id'] ?? '').toString();
              final nType = (data['type'] ?? 'comment').toString();
              final nContent = (data['content'] ?? '').toString();
              final nCreated = (data['created_at'] ?? data['createdAt'] ?? '').toString();

              memoryNotifs[notifId] = ForumNotificationItem(
                id: notifId,
                targetUserId: target,
                senderUserId: sUid,
                senderName: sName,
                postId: pId,
                postTitle: pTitle,
                type: nType,
                content: nContent,
                isRead: isRead,
                createdAt: nCreated,
              );
            }
            emitMerged();
          }, onError: (err) {
            debugPrint('Firestore forum_notifications stream notice: $err');
          });
        } catch (e) {
          debugPrint('Error attaching forum_notifications sub: $e');
        }

        // 1b. Listen to user's own posts and forum_comments in Firestore so Admin comments from Web Admin Dashboard trigger real-time notifications immediately
        try {
          subPosts = _firestore
              .collection('forum_posts')
              .where('user_id', whereIn: targetList)
              .limit(25)
              .snapshots()
              .listen((snap) {
            for (final doc in snap.docs) {
              final d = doc.data();
              final pid = (d['post_id'] ?? d['id'] ?? doc.id).toString().trim();
              final title = (d['title'] ?? 'Forum Post').toString().trim();
              if (pid.isNotEmpty) {
                myPostTitles[pid] = title;
              }
            }
            synthesizeCommentNotifications();
          }, onError: (_) {});

          subComments = _firestore
              .collection('forum_comments')
              .limit(35)
              .snapshots()
              .listen((snap) {
            rawCommentsBuffer
              ..clear()
              ..addAll(snap.docs.map((d) => d.data()));
            synthesizeCommentNotifications();
          }, onError: (_) {});
        } catch (_) {}

        // 2. Real-time stream of user read notification state
        try {
          subUserState = _firestore
              .collection('user_notification_state')
              .doc(cleanUpper)
              .snapshots()
              .listen((docSnap) {
            if (docSnap.exists && docSnap.data() != null) {
              final rList = docSnap.data()!['read_ids'] as List<dynamic>?;
              if (rList != null) {
                firestoreReadIds.addAll(rList.map((e) => e.toString()));
                bool changed = false;
                for (final k in memoryNotifs.keys) {
                  if (firestoreReadIds.contains(k) && !memoryNotifs[k]!.isRead) {
                    final old = memoryNotifs[k]!;
                    memoryNotifs[k] = ForumNotificationItem(
                      id: old.id,
                      targetUserId: old.targetUserId,
                      senderUserId: old.senderUserId,
                      senderName: old.senderName,
                      postId: old.postId,
                      postTitle: old.postTitle,
                      type: old.type,
                      content: old.content,
                      isRead: true,
                      createdAt: old.createdAt,
                    );
                    changed = true;
                  }
                }
                if (changed) emitMerged();
              }
            }
          }, onError: (err) {
            debugPrint('user_notification_state stream notice: $err');
          });
        } catch (_) {}

        // 3. Parallel fetch from MySQL database
        fetchMySQL();

        // 4. Periodic polling fallback (every 25s)
        pollTimer = Timer.periodic(const Duration(seconds: 25), (_) {
          fetchMySQL();
        });
      },
      onCancel: () {
        subFirestoreNotifs?.cancel();
        subUserState?.cancel();
        subPosts?.cancel();
        subComments?.cancel();
        pollTimer?.cancel();
      },
    );

    return controller.stream;
  }

  /// Toggle post like with dual sync (MySQL + Firestore) and notify post author in real-time
  static Future<Map<String, dynamic>?> togglePostLike({
    required String postId,
    required String userId,
    required String userName,
    String? postAuthorId,
    String? postTitle,
  }) async {
    // 1. MySQL update
    Map<String, dynamic>? res;
    try {
      res = await ApiService.toggleForumPostLike(
        postId: postId,
        userId: userId,
      );
    } catch (e) {
      debugPrint('MySQL toggleForumPostLike warning: $e');
    }

    final isLiked = res?['is_liked'] == true;
    final likeCount = res?['likes'] as int?;

    // 2. Firestore post like count update
    try {
      if (likeCount != null) {
        await _firestore.collection('forum_posts').doc(postId).update({
          'likes': likeCount,
          'updated_at': DateTime.now().toString().substring(0, 19),
        });
      } else {
        await _firestore.collection('forum_posts').doc(postId).update({
          'likes': isLiked ? FieldValue.increment(1) : FieldValue.increment(-1),
          'updated_at': DateTime.now().toString().substring(0, 19),
        });
      }
    } catch (e) {
      debugPrint('Firestore post like count notice: $e');
    }

    // 3. If user LIKED the post (and is NOT the author liking their own post),
    // create a real-time LIKE notification for the post author!
    if (isLiked) {
      String targetAuthor = postAuthorId ?? '';
      String title = postTitle ?? '';

      // If authorId not provided, fetch from Firestore forum_posts or fallback to MySQL
      if (targetAuthor.isEmpty || title.isEmpty) {
        try {
          final pDoc = await _firestore.collection('forum_posts').doc(postId).get();
          if (pDoc.exists && pDoc.data() != null) {
            final pData = pDoc.data()!;
            targetAuthor = targetAuthor.isEmpty ? (pData['user_id']?.toString() ?? '') : targetAuthor;
            title = title.isEmpty ? (pData['title']?.toString() ?? 'Forum Post') : title;
          }
        } catch (_) {}

        if (targetAuthor.isEmpty || title.isEmpty) {
          try {
            final mysqlDetail = await ApiService.getForumPostDetail(postId, silent: true);
            if (mysqlDetail != null) {
              targetAuthor = targetAuthor.isEmpty ? (mysqlDetail['user_id']?.toString() ?? '') : targetAuthor;
              title = title.isEmpty ? (mysqlDetail['title']?.toString() ?? 'Forum Post') : title;
            }
          } catch (_) {}
        }
      }

      final cleanTarget = targetAuthor.replaceAll('student_', '').trim().toLowerCase();
      final cleanSender = userId.replaceAll('student_', '').trim().toLowerCase();
      if (cleanTarget.isNotEmpty && cleanTarget != cleanSender) {
        await notifyInteraction(
          notificationId: 'NL_${postId}_${userId.trim()}',
          targetUserId: targetAuthor,
          senderUserId: userId,
          senderName: userName,
          postId: postId,
          postTitle: title,
          type: 'like',
          content: 'liked your post',
        );
      }
    }

    return res;
  }

  /// Create a notification for a post author when someone likes or comments on their post
  static Future<void> notifyInteraction({
    String? notificationId,
    required String targetUserId,
    required String senderUserId,
    required String senderName,
    required String postId,
    required String postTitle,
    required String type, // 'comment', 'like', 'reply'
    required String content,
  }) async {
    final cleanTarget = targetUserId.replaceAll('student_', '').trim();
    final cleanSender = senderUserId.replaceAll('student_', '').trim();
    if (cleanTarget.isEmpty || cleanTarget.toLowerCase() == cleanSender.toLowerCase()) {
      return;
    }

    try {
      final notifId = (notificationId != null && notificationId.isNotEmpty)
          ? notificationId
          : (type == 'like' ? 'NL_${postId}_$cleanSender' : 'N${DateTime.now().millisecondsSinceEpoch}');
      final nowIso = DateTime.now().toString().substring(0, 19);
      final notifDoc = {
        'id': notifId,
        'target_user_id': cleanTarget,
        'target_user_id_raw': targetUserId,
        'sender_user_id': senderUserId,
        'sender_name': senderName,
        'post_id': postId,
        'post_title': postTitle,
        'type': type,
        'content': content,
        'is_read': false,
        'created_at': nowIso,
      };

      await _firestore.collection('forum_notifications').doc(notifId).set(notifDoc);
      debugPrint('🔥 Firestore: notification $notifId dispatched to $cleanTarget ($type from $senderName)');
    } catch (e) {
      debugPrint('Firestore notifyInteraction error: $e');
    }
  }

  /// Mark notification as read (persisted for the user in MySQL & Firestore)
  static Future<void> markNotificationAsRead(String userId, String notificationId) async {
    _localReadNotifIds.add(notificationId);
    final cleanUser = userId.replaceAll('student_', '').trim();

    // Update local memory cache immediately
    if (_cachedNotificationsByUser.containsKey(userId)) {
      _cachedNotificationsByUser[userId] = _cachedNotificationsByUser[userId]!
          .map((n) => n.id == notificationId
              ? ForumNotificationItem(
                  id: n.id,
                  targetUserId: n.targetUserId,
                  senderUserId: n.senderUserId,
                  senderName: n.senderName,
                  postId: n.postId,
                  postTitle: n.postTitle,
                  type: n.type,
                  content: n.content,
                  isRead: true,
                  createdAt: n.createdAt,
                )
              : n)
          .toList();
    }

    // Persist to MySQL database
    try {
      await ApiService.markForumNotificationRead(userId, notificationId);
    } catch (e) {
      debugPrint('MySQL markNotificationAsRead warning: $e');
    }

    // Best-effort Firestore update
    try {
      if (cleanUser.isNotEmpty) {
        await _firestore.collection('user_notification_state').doc(cleanUser).set({
          'read_ids': FieldValue.arrayUnion([notificationId]),
          'updated_at': DateTime.now().toString().substring(0, 19),
        }, SetOptions(merge: true));
      }
      await _firestore
          .collection('forum_notifications')
          .doc(notificationId)
          .update({'is_read': true});
    } catch (e) {
      debugPrint('Firestore markNotificationAsRead notice: $e');
    }
  }

  /// Mark all notifications for a user as read
  static Future<void> markAllNotificationsAsRead(String userId, [List<String>? notifIds]) async {
    if (notifIds != null && notifIds.isNotEmpty) {
      _localReadNotifIds.addAll(notifIds);
    }
    final cleanUser = userId.replaceAll('student_', '').trim();

    // Update local cache immediately so UI reflects read state instantly
    if (_cachedNotificationsByUser.containsKey(userId)) {
      _cachedNotificationsByUser[userId] = _cachedNotificationsByUser[userId]!
          .map((n) => (notifIds == null || notifIds.contains(n.id))
              ? ForumNotificationItem(
                  id: n.id,
                  targetUserId: n.targetUserId,
                  senderUserId: n.senderUserId,
                  senderName: n.senderName,
                  postId: n.postId,
                  postTitle: n.postTitle,
                  type: n.type,
                  content: n.content,
                  isRead: true,
                  createdAt: n.createdAt,
                )
              : n)
          .toList();
    }

    // Persist to MySQL database
    try {
      await ApiService.markAllForumNotificationsRead(userId);
    } catch (e) {
      debugPrint('MySQL markAllNotificationsAsRead warning: $e');
    }

    // Persist to Firestore
    try {
      if (cleanUser.isNotEmpty) {
        final updateData = <String, dynamic>{
          'all_read_at': DateTime.now().toString().substring(0, 19),
          'updated_at': DateTime.now().toString().substring(0, 19),
        };
        if (notifIds != null && notifIds.isNotEmpty) {
          updateData['read_ids'] = FieldValue.arrayUnion(notifIds);
        }
        await _firestore
            .collection('user_notification_state')
            .doc(cleanUser)
            .set(updateData, SetOptions(merge: true));
      }

      if (notifIds != null) {
        for (final id in notifIds) {
          _firestore.collection('forum_notifications').doc(id).update({'is_read': true}).catchError((_) {});
        }
      }
    } catch (e) {
      debugPrint('Firestore markAllNotificationsAsRead notice: $e');
    }
  }

  // =========================================================================
  // 4. REPLACEMENT CLASS REQUESTS (Real-time Stream & Mutations)
  // =========================================================================

  /// Stream replacement class requests in real time.
  /// Whenever an admin approves, rejects, or creates a replacement,
  /// the status change updates on all devices automatically.
  static Stream<List<ReplacementApplication>> streamReplacementRequests({
    String? userId,
  }) {
    return _firestore.collection('replacement_class_requests').limit(100).snapshots().map((snapshot) {
      final list = <ReplacementApplication>[];
      final targetUserId = userId?.trim().toLowerCase();

      for (final doc in snapshot.docs) {
        final data = doc.data() as Map<String, dynamic>? ?? {};
        final docId = doc.id;
        final reqId = data['request_id']?.toString() ?? data['id']?.toString() ?? docId;
        data['request_id'] = reqId;
        data['id'] = reqId;

        if (targetUserId != null && targetUserId.isNotEmpty) {
          final docUser = (data['user_id'] ?? data['staff_user_id'] ?? '').toString().trim().toLowerCase();
          final docStaff = (data['staff_name'] ?? '').toString().trim().toLowerCase();
          if (docUser.isNotEmpty && docUser != targetUserId && !docStaff.contains(targetUserId)) {
            continue;
          }
        }

        try {
          list.add(ReplacementApplication.fromJson(data));
        } catch (e) {
          debugPrint('Error parsing Firestore ReplacementApplication ($docId): $e');
        }
      }

      // Deduplicate: If there are multiple entries for the same course slot and replacement session,
      // prefer official sequential MySQL IDs (e.g. REQ0000012) over millisecond IDs (e.g. REQ1795133104780).
      list.sort((a, b) {
        final aIsTimestamp = a.id.length > 13;
        final bIsTimestamp = b.id.length > 13;
        if (aIsTimestamp != bIsTimestamp) {
          return aIsTimestamp ? 1 : -1;
        }
        return b.id.compareTo(a.id);
      });

      final deduped = <ReplacementApplication>[];
      final seenSigs = <String>{};
      final seenIds = <String>{};

      for (final app in list) {
        final sig = '${app.courseCode}_${app.slotId}_${app.replacementDate}_${app.replacementTime}';
        if (seenIds.contains(app.id) || seenSigs.contains(sig)) {
          // Clean up orphaned millisecond document from Firestore in background
          if (app.id.length > 13) {
            _firestore.collection('replacement_class_requests').doc(app.id).delete().catchError((_) {});
          }
          continue;
        }
        seenIds.add(app.id);
        seenSigs.add(sig);
        deduped.add(app);
      }

      // Always sort by updated_at descending (current updated will be on top)
      deduped.sort((a, b) {
        final uA = (a.updatedAt != null && a.updatedAt!.trim().isNotEmpty)
            ? a.updatedAt!.trim()
            : (a.createdAt?.trim() ?? '');
        final uB = (b.updatedAt != null && b.updatedAt!.trim().isNotEmpty)
            ? b.updatedAt!.trim()
            : (b.createdAt?.trim() ?? '');
        if (uA.isNotEmpty && uB.isNotEmpty && uA != uB) {
          return uB.compareTo(uA);
        }
        if (uB.isNotEmpty && uA.isEmpty) return 1;
        if (uA.isNotEmpty && uB.isEmpty) return -1;
        return b.id.compareTo(a.id);
      });
      return deduped;
    });
  }

  /// Create a replacement class request in Firestore
  static Future<String?> createReplacementRequest({
    String? requestId,
    required String userId,
    required String slotId,
    required int weekNumber,
    required String staffName,
    required String courseCode,
    required String courseName,
    required String originalDate,
    required String originalTime,
    String? originalVenue,
    required String replacementDate,
    required String replacementTime,
    required String venue,
    required String reason,
    String? supportingDocument,
    String? documentData,
    String? documentUrl,
  }) async {
    // 1. Dual sync to MySQL (only if not already created)
    String? reqId = requestId;
    if (reqId == null || reqId.isEmpty) {
      try {
        reqId = await ApiService.createReplacementRequest(
          userId: userId,
          slotId: slotId,
          weekNumber: weekNumber,
          staffName: staffName,
          courseCode: courseCode,
          courseName: courseName,
          originalDate: originalDate,
          originalTime: originalTime,
          replacementDate: replacementDate,
          replacementTime: replacementTime,
          venue: venue,
          reason: reason,
          fileName: supportingDocument,
          documentData: documentData,
        );
      } catch (e) {
        debugPrint('MySQL replacement request warning: $e');
      }
    }

    if (reqId == null || reqId.isEmpty || !RegExp(r'^REQ\d+$').hasMatch(reqId)) {
      debugPrint('MySQL replacement request failed or returned invalid ID ($reqId). Skipping Firestore write to prevent corruption.');
      return null;
    }

    final finalRequestId = reqId;
    final nowIso = DateTime.now().toString().substring(0, 19);
    final safeDocName = (supportingDocument != null && supportingDocument.isNotEmpty)
        ? supportingDocument.replaceAll(RegExp(r'[^a-zA-Z0-9_\.-]'), '_')
        : '';
    final resolvedDocUrl = documentUrl ?? (safeDocName.isNotEmpty ? 'uploads/documents/${finalRequestId}_$safeDocName' : null);

    final reqDoc = <String, dynamic>{
      'id': finalRequestId,
      'request_id': finalRequestId,
      'user_id': userId,
      'staff_user_id': userId,
      'slot_id': slotId,
      'week_number': weekNumber,
      'staff_name': staffName,
      'course_code': courseCode,
      'course_name': courseName,
      'original_date': originalDate,
      'original_time': originalTime,
      'orig_venue': originalVenue ?? '',
      'original_venue': originalVenue ?? '',
      'replacement_date': replacementDate,
      'replacement_time': replacementTime,
      'venue': venue,
      'reason': reason,
      'status': 'Pending',
      'reviewed_by': 'Unreviewed',
      'remarks': '',
      'supporting_document': supportingDocument,
      'document_url': ?resolvedDocUrl,
      if (documentData != null && documentData.length < 800000) 'document_data': documentData,
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    // 2. Write to Firestore - triggers real-time detection on all student/staff views
    try {
      await _firestore
          .collection('replacement_class_requests')
          .doc(finalRequestId)
          .set(reqDoc);
    } catch (e) {
      debugPrint('Firestore createReplacementRequest error: $e');
    }

    return finalRequestId;
  }

  /// Cancel a replacement request in Firestore
  static Future<void> cancelReplacementRequest(String requestId) async {
    try {
      await _firestore
          .collection('replacement_class_requests')
          .doc(requestId)
          .update({
        'status': 'Cancelled',
        'updated_at': DateTime.now().toString().substring(0, 19),
      });
    } catch (e) {
      debugPrint('Firestore cancelReplacementRequest error: $e');
    }

    // Sync to MySQL
    try {
      await ApiService.cancelReplacementRequest(requestId: requestId);
    } catch (e) {
      debugPrint('MySQL cancelReplacementRequest warning: $e');
    }
  }

  // =========================================================================
  // 5. LEAVE APPLICATIONS (Real-time Stream & Dual Sync)
  // =========================================================================

  /// Stream leave applications in real time from Firestore.
  /// When an admin approves or rejects, the status badge updates instantly on the student/staff device without refresh!
  static Stream<List<LeaveApplication>> streamLeaveApplications({String? studentId}) {
    Query query = _firestore.collection('leave_applications');
    if (studentId != null && studentId.isNotEmpty) {
      final intId = int.tryParse(studentId);
      if (intId != null) {
        query = query.where(
          Filter.or(
            Filter('student_id', isEqualTo: studentId),
            Filter('student_id', isEqualTo: intId),
            Filter('studentId', isEqualTo: studentId),
          ),
        );
      } else {
        query = query.where(
          Filter.or(
            Filter('student_id', isEqualTo: studentId),
            Filter('studentId', isEqualTo: studentId),
          ),
        );
      }
    }

    return query.limit(40).snapshots().map((snapshot) {
      final list = <LeaveApplication>[];
      for (final doc in snapshot.docs) {
        // Auto-cleanup obsolete or corrupted IDs (e.g. timestamp fallback LEAVE_..._1795... or LEAVE_LIEWJY-WM23...)
        if (RegExp(r'_\d{12,}$').hasMatch(doc.id) ||
            !RegExp(r'^LEAVE_\d+_\d{8}_\d{6}_\d{3,5}$').hasMatch(doc.id) ||
            doc.id == 'LEAVE_2500001_20261123_082458_00005') {
          _firestore.collection('leave_applications').doc(doc.id).delete().catchError((_) {});
          continue;
        }

        final data = doc.data() as Map<String, dynamic>? ?? {};
        data['application_id'] = data['application_id'] ?? data['id'] ?? doc.id;
        data['id'] = data['application_id'];
        try {
          list.add(LeaveApplication.fromJson(data));
        } catch (e) {
          debugPrint('Error parsing Firestore LeaveApplication (${doc.id}): $e');
        }
      }
      list.sort((a, b) => (b.createdAt ?? b.startDate).compareTo(a.createdAt ?? a.startDate));
      return list;
    });
  }

  /// Submit leave application with dual sync (MySQL + Firestore).
  /// Strictly requires MySQL insertion success and valid sequential ID before writing to Firestore.
  static Future<Map<String, dynamic>> applyLeaveApplication({
    required String studentId,
    required String studentName,
    required String startDate,
    required String endDate,
    required String reasonCategory,
    required String reason,
    String? supportingDocument,
    String? documentData,
  }) async {
    // 1. MySQL sync
    Map<String, dynamic> res = {};
    try {
      res = await ApiService.applyLeaveApplication(
        studentId: studentId,
        studentName: studentName,
        startDate: startDate,
        endDate: endDate,
        reasonCategory: reasonCategory,
        reason: reason,
        supportingDocument: supportingDocument,
        documentData: documentData,
      );
    } catch (e) {
      debugPrint('MySQL applyLeaveApplication warning: $e');
    }

    final isSuccess = (res['status'] == 'success' || res['success'] == true);
    final appId = res['application_id']?.toString() ?? res['data']?['application_id']?.toString();

    // STRICT CONSISTENCY: Only insert into Firestore if MySQL successfully inserted and returned a valid sequential application_id
    if (!isSuccess || appId == null || appId.isEmpty || !RegExp(r'^LEAVE_\d+_\d{8}_\d{6}_\d{3,5}$').hasMatch(appId)) {
      debugPrint('❌ Leave application rejected or failed in MySQL. Skipping Firestore write. Response: $res');
      return res.isNotEmpty
          ? res
          : {
              'status': 'error',
              'success': false,
              'message': 'Failed to submit leave application. Please check your network and try again.',
            };
    }

    final nowIso = DateTime.now().toString().substring(0, 19);

    final docData = <String, dynamic>{
      'id': appId,
      'application_id': appId,
      'student_id': studentId,
      'student_name': studentName,
      'start_date': startDate,
      'end_date': endDate,
      'reason_category': reasonCategory,
      'reason': reason,
      'status': 'Pending',
      'supporting_document': supportingDocument,
      'admin_remarks': '',
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    // 2. Firestore write to 'leave_applications'
    try {
      await _firestore.collection('leave_applications').doc(appId).set(docData);
      debugPrint('🔥 Firestore leave application created in leave_applications: doc=$appId');
    } catch (e) {
      debugPrint('❌ Firestore applyLeaveApplication error: $e');
    }

    return res;
  }

  /// Update leave application status (Approve / Reject) in Firestore + MySQL
  static Future<void> updateLeaveApplicationStatus({
    required String applicationId,
    required String status,
    String? adminRemarks,
  }) async {
    final nowIso = DateTime.now().toString().substring(0, 19);
    final updateData = {
      'status': status,
      'admin_remarks': adminRemarks ?? '',
      'updated_at': nowIso,
    };
    try {
      await _firestore.collection('leave_applications').doc(applicationId).update(updateData);
    } catch (e) {
      debugPrint('Firestore updateLeaveApplicationStatus error: $e');
    }

    try {
      await ApiService.updateLeaveApplicationStatus(
        applicationId: applicationId,
        status: status,
        adminRemarks: adminRemarks,
      );
    } catch (e) {
      debugPrint('MySQL updateLeaveApplicationStatus warning: $e');
    }
  }

  /// Cancel leave application in Firestore + MySQL
  static Future<void> cancelLeaveApplication({
    required String applicationId,
    String? studentId,
  }) async {
    final nowIso = DateTime.now().toString().substring(0, 19);
    final cancelData = {
      'status': 'Cancelled',
      'updated_at': nowIso,
    };
    try {
      await _firestore.collection('leave_applications').doc(applicationId).update(cancelData);
    } catch (e) {
      debugPrint('Firestore cancelLeaveApplication error: $e');
    }

    if (studentId != null && studentId.isNotEmpty) {
      try {
        await ApiService.cancelLeaveApplication(
          applicationId: applicationId,
          studentId: studentId,
        );
      } catch (e) {
        debugPrint('MySQL cancelLeaveApplication warning: $e');
      }
    }
  }

  /// Sync leave applications from MySQL into Firestore so `leave_applications`
  /// collection automatically appears in Firebase Console!
  static Future<void> syncLeavesToFirestore(List<LeaveApplication> leaves) async {
    for (final l in leaves) {
      if (l.id.isEmpty) continue;
      final docData = {
        'id': l.id,
        'application_id': l.id,
        'student_id': l.studentId,
        'student_name': l.studentName,
        'start_date': l.startDate,
        'end_date': l.endDate,
        'reason_category': l.reasonCategory,
        'reason': l.reason,
        'status': l.status,
        'supporting_document': l.supportingDocument,
        'admin_remarks': l.adminRemarks ?? '',
        'created_at': l.createdAt ?? DateTime.now().toString().substring(0, 19),
        'updated_at': l.updatedAt ?? DateTime.now().toString().substring(0, 19),
      };
      try {
        await _firestore.collection('leave_applications').doc(l.id).set(docData, SetOptions(merge: true));
      } catch (e) {
        debugPrint('Firestore syncLeaves error: $e');
      }
    }
  }

  // ──────────────────────────────────────────────────────────────────────────
  // 6. Lost & Found Dual-Sync & Realtime Streams (`lost_found_items`)
  // ──────────────────────────────────────────────────────────────────────────

  /// Stream real-time lost and found items directly from Cloud Firestore
  static Stream<List<LostItem>> streamLostFoundItems({String? itemType, String? category}) {
    Query query = _firestore.collection('lost_found_items');

    return query.limit(40).snapshots().map((snapshot) {
      final items = snapshot.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        return LostItem.fromJson(data);
      }).where((item) {
        // Admin posts are view-only and automatically hidden after 30 days
        if (item.isAdminPost && item.isExpiredAdminPost) return false;
        if (itemType != null && itemType.isNotEmpty && itemType.toLowerCase() != 'all') {
          if (item.type.name.toLowerCase() != itemType.toLowerCase()) return false;
        }
        if (category != null && category.isNotEmpty && category != 'All' && category != 'For You') {
          if (item.category.toLowerCase() != category.toLowerCase()) return false;
        }
        return true;
      }).toList();

      items.sort((a, b) => b.id.compareTo(a.id));
      return items;
    });
  }

  /// Create a new Lost & Found item: dual-syncs to MySQL RDS (`lost_found_items` and `lost_found_images`)
  /// and Firestore collection `lost_found_items`.
  static Future<String?> createLostFoundItem({
    required String userId,
    required String itemType, // 'Lost' or 'Found'
    required String title,
    required String category,
    required String description,
    required String location,
    String? dateReported,
    required String image, // 1 image base64 data URI
    String? status,
    String? matchedItemId,
    String? authorName,
    String? contact,
  }) async {
    final nowIso = DateTime.now().toString().substring(0, 19);
    final reportDate = dateReported ?? DateTime.now().toIso8601String().substring(0, 10);
    String? assignedId;

    // 1. Write to MySQL RDS (lost_found_items + lost_found_images)
    try {
      final rdsRes = await ApiService.reportLostFoundItemDetail(
        userId: userId,
        itemType: itemType,
        title: title,
        category: category,
        description: description,
        location: location,
        dateReported: reportDate,
        imageUrl: image,
        images: [image],
        status: status ?? 'Pending',
        matchedItemId: matchedItemId,
      );
      if (rdsRes != null && rdsRes['item_id'] != null) {
        assignedId = rdsRes['item_id'].toString();
        debugPrint('RDS lost & found item created: $assignedId');
      }
    } catch (e) {
      debugPrint('RDS createLostFoundItem error: $e');
    }

    if (assignedId == null || assignedId.isEmpty || !RegExp(r'^LF\d+$').hasMatch(assignedId)) {
      debugPrint('RDS failed to create item or returned invalid item_id ($assignedId). Skipping Firestore write.');
      return null;
    }

    // 2. Write to Cloud Firestore collection 'lost_found_items'
    try {
      final isAdmin = userId.toUpperCase().startsWith('A') || (authorName ?? '').toLowerCase().contains('admin');
      final docData = {
        'item_id': assignedId,
        'id': assignedId,
        'user_id': userId,
        'author_name': isAdmin ? 'TAR UMT Administration' : (authorName ?? 'Student'),
        'contact': isAdmin ? 'admin@tarc.edu.my' : (contact ?? userId),
        'user_email': isAdmin ? 'admin@tarc.edu.my' : contact,
        'is_admin': isAdmin,
        'posted_by_admin': isAdmin,
        'user_role': isAdmin ? 'Admin' : 'Student',
        'item_type': itemType,
        'title': title,
        'category': category,
        'description': description,
        'location': location,
        'date_reported': reportDate,
        'status': status ?? 'Pending',
        'matched_item_id': matchedItemId,
        'image_url': image,
        'images': [image],
        'created_at': nowIso,
        'updated_at': nowIso,
      };
      await _firestore.collection('lost_found_items').doc(assignedId).set(docData);
      debugPrint('🔥 Firestore lost & found item created in lost_found_items: doc=$assignedId');
    } catch (e) {
      debugPrint('Firestore createLostFoundItem error: $e');
    }

    return assignedId;
  }

  /// Update item status and match link in both RDS and Firestore
  static Future<void> updateLostFoundItemStatus({
    required String itemId,
    required String status,
    String? matchedItemId,
    String? otherItemId,
    String? otherStatus,
    double? similarityScore,
  }) async {
    final nowIso = DateTime.now().toString().substring(0, 19);

    // 1. MySQL RDS update
    try {
      await ApiService.updateLostFoundStatus(
        itemId: itemId,
        status: status,
        matchedItemId: matchedItemId,
        otherItemId: otherItemId,
        otherStatus: otherStatus,
        similarityScore: similarityScore,
      );
    } catch (e) {
      debugPrint('MySQL updateLostFoundStatus error: $e');
    }

    // 2. Firestore updates
    try {
      final updatePayload = <String, dynamic>{
        'status': status,
        'updated_at': nowIso,
      };
      if (matchedItemId != null) {
        updatePayload['matched_item_id'] = matchedItemId;
      }
      await _firestore.collection('lost_found_items').doc(itemId).update(updatePayload);

      if (otherItemId != null && otherStatus != null) {
        await _firestore.collection('lost_found_items').doc(otherItemId).update({
          'status': otherStatus,
          'matched_item_id': itemId,
          'updated_at': nowIso,
        });
      }
    } catch (e) {
      debugPrint('Firestore updateLostFoundItemStatus error: $e');
    }
  }

  /// Synchronize existing items into Firestore collection 'lost_found_items'
  static Future<void> syncLostFoundToFirestore(List<LostItem> items) async {
    for (final item in items) {
      final docData = {
        'item_id': item.id,
        'id': item.id,
        'user_id': (item.userId != null && item.userId!.isNotEmpty) ? item.userId : item.contact,
        'contact': item.isAdminPost ? 'admin@tarc.edu.my' : item.contact,
        'user_email': item.isAdminPost ? 'admin@tarc.edu.my' : item.contact,
        'author_name': item.isAdminPost ? 'TAR UMT Administration' : item.author,
        'is_admin': item.isAdminPost,
        'posted_by_admin': item.isAdminPost,
        'user_role': item.isAdminPost ? 'Admin' : (item.userRole ?? 'Student'),
        'item_type': item.type.name,
        'title': item.title,
        'category': item.category,
        'description': item.description,
        'location': item.location,
        'date_reported': item.date,
        'status': item.status,
        'matched_item_id': item.matchedItemId,
        'images': item.images,
        'image_url': (item.images != null && item.images!.isNotEmpty) ? item.images!.first : null,
      };
      try {
        await _firestore.collection('lost_found_items').doc(item.id).set(docData, SetOptions(merge: true));
      } catch (e) {
        debugPrint('Firestore syncLostFound error: $e');
      }
    }
  }

  /// Soft delete lost & found post in Firestore
  static Future<void> deleteLostFoundItem(String itemId) async {
    try {
      await _firestore.collection('lost_found_items').doc(itemId).update({
        'status': 'Deleted',
        'updated_at': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      debugPrint('Firestore deleteLostFoundItem error: $e');
    }
  }

  // ─── LOST & FOUND MATCH CHAT & STATE MANAGEMENT ───────────────────────

  /// Real-time chat messages stream combining all possible Firestore sources:
  /// 1. Top-level `lost_found_chats` collection where match_id == matchId (PRIMARY)
  /// 2. `lost_found_matches/{matchId}/messages` subcollection
  /// 3. `matches/{matchId}/messages` subcollection
  /// 4. `lost_found_matches/{matchId}` document `messages` array
  /// 5. `matches/{matchId}` document `messages` array
  /// 6. Top-level `lost_found_messages` collection where match_id == matchId
  static Stream<List<LostFoundChatMessage>> streamMatchMessages(String matchId) {
    if (matchId.isEmpty) return const Stream.empty();

    late StreamController<List<LostFoundChatMessage>> controller;
    final Map<String, LostFoundChatMessage> messagesMap = {};
    final List<StreamSubscription> subscriptions = [];

    void emitMergedMessages() {
      if (controller.isClosed) return;
      final sortedList = messagesMap.values.toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      controller.add(sortedList);
    }

    controller = StreamController<List<LostFoundChatMessage>>.broadcast(
      onListen: () {
        // Emit initial empty/cached state immediately so UI NEVER gets stuck on loading spinner
        emitMergedMessages();

        // Source 1 (PRIMARY): Top-level collection `lost_found_chats` capped at 50 messages
        try {
          final sub1 = _firestore
              .collection('lost_found_chats')
              .where('match_id', isEqualTo: matchId)
              .limit(50)
              .snapshots()
              .listen((snap) {
            for (final doc in snap.docs) {
              try {
                final msg = LostFoundChatMessage.fromFirestore(doc.data(), doc.id);
                messagesMap[msg.id] = msg;
              } catch (_) {}
            }
            emitMergedMessages();
          }, onError: (e) {
            debugPrint('Firestore streamMatchMessages lost_found_chats notice: $e');
            emitMergedMessages();
          });
          subscriptions.add(sub1);
        } catch (e) {
          debugPrint('Error attaching lost_found_chats sub: $e');
          emitMergedMessages();
        }

        // Source 2: Parent match document for status / last_message updates
        try {
          final subDoc = _firestore
              .collection('lost_found_matches')
              .doc(matchId)
              .snapshots()
              .listen((docSnap) {
            if (docSnap.exists && docSnap.data() != null) {
              final data = docSnap.data()!;
              final arr = data['messages'] as List<dynamic>?;
              if (arr != null) {
                for (final item in arr) {
                  if (item is Map<String, dynamic>) {
                    try {
                      final msg = LostFoundChatMessage.fromFirestore(item, item['id']?.toString() ?? '');
                      messagesMap[msg.id] = msg;
                    } catch (_) {}
                  }
                }
                emitMergedMessages();
              }
            }
          }, onError: (_) {});
          subscriptions.add(subDoc);
        } catch (_) {}
      },
      onCancel: () {
        for (final s in subscriptions) {
          s.cancel();
        }
      },
    );

    return controller.stream;
  }

  /// Listen to match document updates (status, proof photo, etc.)
  static Stream<DocumentSnapshot<Map<String, dynamic>>> streamMatchDocument(String matchId) {
    if (matchId.isEmpty) return const Stream.empty();
    return _firestore.collection('lost_found_matches').doc(matchId).snapshots();
  }

  /// Send a message in the match chat room (resilient multi-target persistence)
  static Future<void> sendMatchMessage({
    required String matchId,
    required String senderId,
    required String senderName,
    required String text,
    String type = 'text', // 'text', 'system', 'image'
    String? imageUrl,
  }) async {
    if (matchId.isEmpty) return;
    // Reject and purge malformed match IDs (e.g. M_LF00000018) from Firestore
    if (matchId.startsWith('M_LF') || !RegExp(r'^M\d+$', caseSensitive: false).hasMatch(matchId)) {
      debugPrint('Skipping writing invalid matchId $matchId to Firestore lost_found_matches');
      _firestore.collection('lost_found_matches').doc(matchId).delete().catchError((_) {});
      return;
    }

    // Ensure Firebase Authentication context is active so Firestore Security Rules pass
    if (FirebaseAuth.instance.currentUser == null) {
      try {
        await FirebaseAuth.instance.signInAnonymously();
      } catch (authErr) {
        debugPrint('Firebase anonymous auth fallback notice: $authErr');
      }
    }

    final nowIso = DateTime.now().toIso8601String();
    final messageId = 'msg_${DateTime.now().millisecondsSinceEpoch}_${senderId.hashCode.abs() % 10000}';
    final messageData = {
      'id': messageId,
      'match_id': matchId,
      'sender_id': senderId,
      'sender_name': senderName,
      'text': text,
      'type': type,
      'image_url': imageUrl,
      'created_at': nowIso,
    };

    bool anySucceeded = false;
    Object? lastError;

    // 1. PRIMARY: Write to top-level collection `lost_found_chats`
    try {
      await _firestore
          .collection('lost_found_chats')
          .doc(messageId)
          .set(messageData);
      anySucceeded = true;
      debugPrint('🔥 Firestore: Wrote to lost_found_chats/$messageId');
    } catch (e) {
      debugPrint('Firestore write to lost_found_chats error: $e');
      lastError = e;
    }

    // 2. Write to lost_found_matches/{matchId}/messages/{messageId} subcollection
    try {
      await _firestore
          .collection('lost_found_matches')
          .doc(matchId)
          .collection('messages')
          .doc(messageId)
          .set(messageData);
      anySucceeded = true;
      debugPrint('🔥 Firestore: Wrote to lost_found_matches/$matchId/messages/$messageId');
    } catch (e) {
      debugPrint('Firestore write to lost_found_matches subcollection error: $e');
      lastError = e;
    }



    // 4. Write to top-level collection lost_found_messages/{messageId}
    try {
      await _firestore.collection('lost_found_messages').doc(messageId).set(messageData);
      anySucceeded = true;
      debugPrint('🔥 Firestore: Wrote to lost_found_messages/$messageId');
    } catch (e) {
      debugPrint('Firestore write to lost_found_messages error: $e');
      lastError = e;
    }

    // 5. Update parent docs with last_message & messages array
    try {
      await _firestore.collection('lost_found_matches').doc(matchId).set({
        'match_id': matchId,
        'last_message': text,
        'last_sender': senderName,
        'updated_at': nowIso,
        'messages': FieldValue.arrayUnion([messageData]),
      }, SetOptions(merge: true));
      anySucceeded = true;
    } catch (_) {}



    if (!anySucceeded && lastError != null) {
      debugPrint('🔥 Firestore all chat write attempts failed: $lastError');
      throw lastError;
    }
  }

  /// Sync Match metadata (status, proof photo, items) to Firestore
  static Future<void> syncMatchStatusToFirestore({
    required String matchId,
    required String status,
    String? lostItemId,
    String? foundItemId,
    String? proofImage,
    String? finderId,
    String? ownerId,
  }) async {
    if (matchId.isEmpty) return;
    // Reject and purge malformed match IDs (e.g. M_LF00000018) from Firestore
    if (matchId.startsWith('M_LF') || !RegExp(r'^M\d+$', caseSensitive: false).hasMatch(matchId)) {
      debugPrint('Skipping writing invalid matchId $matchId to Firestore lost_found_matches');
      _firestore.collection('lost_found_matches').doc(matchId).delete().catchError((_) {});
      return;
    }

    // Ensure Firebase Authentication context is active so Firestore Security Rules pass
    if (FirebaseAuth.instance.currentUser == null) {
      try {
        await FirebaseAuth.instance.signInAnonymously();
      } catch (authErr) {
        debugPrint('Firebase anonymous auth fallback notice: $authErr');
      }
    }

    final nowIso = DateTime.now().toIso8601String();
    final data = <String, dynamic>{
      'match_id': matchId,
      'status': status,
      'updated_at': nowIso,
    };
    if (lostItemId != null) data['lost_item_id'] = lostItemId;
    if (foundItemId != null) data['found_item_id'] = foundItemId;
    if (proofImage != null) data['proof_image'] = proofImage;
    if (finderId != null) data['finder_id'] = finderId;
    if (ownerId != null) data['owner_id'] = ownerId;

    try {
      await _firestore.collection('lost_found_matches').doc(matchId).set(data, SetOptions(merge: true));
      final statusLower = status.toLowerCase();
      if (['closed', 'claimed', 'pending claim', 'matched'].contains(statusLower)) {
        if (lostItemId != null && lostItemId.isNotEmpty) {
          final itemUpdate = <String, dynamic>{
            'status': status,
            'updated_at': nowIso,
          };
          if (foundItemId != null && foundItemId.isNotEmpty) {
            itemUpdate['matched_item_id'] = foundItemId;
          }
          if (proofImage != null) itemUpdate['proof_image'] = proofImage;
          await _firestore.collection('lost_found_items').doc(lostItemId).set(itemUpdate, SetOptions(merge: true));
        }
        if (foundItemId != null && foundItemId.isNotEmpty) {
          final itemUpdate = <String, dynamic>{
            'status': status,
            'updated_at': nowIso,
          };
          if (lostItemId != null && lostItemId.isNotEmpty) {
            itemUpdate['matched_item_id'] = lostItemId;
          }
          if (proofImage != null) itemUpdate['proof_image'] = proofImage;
          await _firestore.collection('lost_found_items').doc(foundItemId).set(itemUpdate, SetOptions(merge: true));
        }
      }
    } catch (e) {
      debugPrint('Firestore syncMatchStatusToFirestore error: $e');
    }
  }

  /// Stream document snapshot for a match in lost_found_matches for live status updates
  static Stream<DocumentSnapshot<Map<String, dynamic>>> streamMatchDoc(String matchId) {
    return _firestore.collection('lost_found_matches').doc(matchId).snapshots();
  }
}
