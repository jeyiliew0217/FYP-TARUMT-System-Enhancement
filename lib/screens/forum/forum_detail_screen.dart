import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/forum_models.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/device_notification_service.dart';
import 'package:tarumt_portal_1/services/firebase_realtime_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/services/forum_recommendation_service.dart';
import 'package:tarumt_portal_1/widgets/custom_switch.dart';
import 'package:tarumt_portal_1/widgets/safe_image_widget.dart';
import 'package:tarumt_portal_1/widgets/swipeable_image_gallery.dart';

class ForumDetailScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;
  final String postId;
  final List<ForumPost>? posts;
  final List<ForumComment>? comments;
  final VoidCallback onBack;
  final Function(String postId, String commentBody, bool isAnon)? onAddComment;
  final Function(String postId)? onToggleLike;

  const ForumDetailScreen({
    super.key,
    required this.user,
    required this.theme,
    required this.postId,
    this.posts,
    this.comments,
    required this.onBack,
    this.onAddComment,
    this.onToggleLike,
  });

  @override
  State<ForumDetailScreen> createState() => _ForumDetailScreenState();
}

class _ForumDetailScreenState extends State<ForumDetailScreen> {
  final TextEditingController _commentController = TextEditingController();
  final TextEditingController _subReplyController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();
  final List<String> _commentImages = [];
  final List<String> _subReplyImages = [];
  bool _isAnon = false;
  bool _isSubReplyAnon = false;
  bool _isLoading = true;
  bool _isSubmittingComment = false;
  bool _isSubmittingSubReply = false;
  String? _activeReplyCommentId;
  final Set<String> _collapsedCommentIds = {};
  ForumPost? _loadedPost;
  List<ForumComment> _loadedComments = [];
  StreamSubscription<List<ForumComment>>? _commentsSub;
  late final Stopwatch _dwellStopwatch;

  List<ForumComment> _mergeCommentLists(List<ForumComment> primary, List<ForumComment> secondary) {
    final Map<String, ForumComment> byId = {};
    for (final c in primary) {
      if (c.id.isNotEmpty) byId[c.id] = c;
    }
    for (final sc in secondary) {
      if (sc.id.isEmpty) continue;
      final existing = byId[sc.id];
      if (existing == null) {
        byId[sc.id] = sc;
      } else if ((existing.images == null || existing.images!.isEmpty) &&
          sc.images != null &&
          sc.images!.isNotEmpty) {
        byId[sc.id] = ForumComment(
          id: existing.id,
          postId: existing.postId,
          parentId: existing.parentId ?? sc.parentId,
          userId: existing.userId.isNotEmpty ? existing.userId : sc.userId,
          author: existing.author,
          role: existing.role,
          body: existing.body.isNotEmpty ? existing.body : sc.body,
          date: existing.date.isNotEmpty ? existing.date : sc.date,
          avatar: existing.avatar,
          anonymous: existing.anonymous,
          images: sc.images,
        );
      }
    }
    final merged = byId.values.toList();
    // Sort from new to previous based on current date time (newest first)
    merged.sort((a, b) {
      final dtA = DateTime.tryParse(a.date.replaceAll(' ', 'T')) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final dtB = DateTime.tryParse(b.date.replaceAll(' ', 'T')) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final cmp = dtB.compareTo(dtA);
      if (cmp != 0) return cmp;
      return b.id.compareTo(a.id);
    });
    return merged;
  }

  Future<void> _pickImages({required bool isSubReply}) async {
    final targetList = isSubReply ? _subReplyImages : _commentImages;
    final currentCount = targetList.length;
    if (currentCount >= 9) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maximum 9 images per comment reached.')),
      );
      return;
    }

    try {
      final pickedFiles = await _imagePicker.pickMultiImage(
        imageQuality: 70,
        maxWidth: 1200,
        maxHeight: 1200,
      );
      if (pickedFiles.isEmpty) return;

      final remainingSlots = 9 - currentCount;
      final filesToProcess = pickedFiles.take(remainingSlots).toList();

      for (final f in filesToProcess) {
        final bytes = await f.readAsBytes();
        final b64 = base64Encode(bytes);
        final mime = f.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
        targetList.add('data:$mime;base64,$b64');
      }

      if (pickedFiles.length > remainingSlots && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Added images up to the 9 image limit.')),
        );
      }

      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Error picking comment images: $e');
    }
  }

  void _removeImage(int index, {required bool isSubReply}) {
    setState(() {
      if (isSubReply) {
        if (index < _subReplyImages.length) _subReplyImages.removeAt(index);
      } else {
        if (index < _commentImages.length) _commentImages.removeAt(index);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _dwellStopwatch = Stopwatch()..start();
    _fetchDetail();
    _commentsSub = FirebaseRealtimeService.streamForumComments(widget.postId).listen((fsComments) {
      if (mounted && fsComments.isNotEmpty) {
        setState(() {
          _loadedComments = _mergeCommentLists(_loadedComments, fsComments);
        });
      }
    });
  }

  Future<void> _fetchDetail({bool silent = false}) async {
    if (!silent) {
      setState(() => _isLoading = true);
    }
    try {
      final detailData = await ApiService.getForumPostDetail(
        widget.postId,
        userId: widget.user.id,
        silent: silent,
      );
      if (detailData != null) {
        final post = ForumPost.fromJson(detailData);
        final rawComments = detailData['comments'] as List<dynamic>? ?? [];
        var comments = rawComments
            .map((c) => ForumComment.fromJson(c as Map<String, dynamic>))
            .toList();

        // Merge with Firestore comments & existing optimistic comments so comment images are never lost
        try {
          final fsSnap = await FirebaseFirestore.instance
              .collection('forum_comments')
              .where('post_id', isEqualTo: widget.postId)
              .get();
          final fsComments = <ForumComment>[];
          for (final doc in fsSnap.docs) {
            final data = Map<String, dynamic>.from(doc.data());
            final st = (data['status']?.toString() ?? 'active').toLowerCase();
            if (st == 'hidden' || st == 'deleted') continue;
            // Clean up orphaned millisecond document (e.g. C1795339438617) if present
            if (doc.id.length > 10 && doc.id.startsWith('C17')) {
              doc.reference.delete().catchError((_) {});
              continue;
            }
            data['comment_id'] = data['comment_id'] ?? data['commentId'] ?? data['id'] ?? doc.id;
            data['id'] = data['comment_id'];
            fsComments.add(ForumComment.fromJson(data));
          }
          comments = _mergeCommentLists(comments, fsComments);
        } catch (_) {}

        comments = _mergeCommentLists(comments, _loadedComments);

        if (mounted) {
          setState(() {
            _loadedPost = post;
            _loadedComments = comments;
            _isLoading = false;
          });

          // Log real-time view interaction with the actual post category (once per screen entry)
          if (!silent) {
            ForumRecommendationService().recordInteraction(
              postId: post.id,
              category: post.category,
              interactionType: 'view',
              userId: widget.user.id,
            );
          }
        }
        return;
      }
    } catch (e) {
      debugPrint('Error loading post detail from DB: $e');
    }

    if (silent) return;

    // Fallback 1: Query Firestore `forum_posts` directly in case MySQL post hasn't synced
    try {
      final fDoc = await FirebaseFirestore.instance.collection('forum_posts').doc(widget.postId).get();
      if (fDoc.exists && fDoc.data() != null) {
        final fData = Map<String, dynamic>.from(fDoc.data()!);
        fData['id'] = fData['id'] ?? fDoc.id;
        final fPost = ForumPost.fromJson(fData);
        if (mounted) {
          setState(() {
            _loadedPost = fPost;
            _isLoading = false;
          });
          return;
        }
      }
    } catch (e) {
      debugPrint('Firestore fallback error for post detail: $e');
    }

    // Fallback 2: Fallback to passed posts if any
    if (mounted) {
      final fallbackPosts = widget.posts ?? [];
      final found = fallbackPosts.isNotEmpty
          ? fallbackPosts.firstWhere(
              (p) => p.id == widget.postId,
              orElse: () => fallbackPosts.first,
            )
          : null;
      final fallbackComments = widget.comments ?? [];
      setState(() {
        _loadedPost = found;
        _loadedComments = fallbackComments.where((c) => c.postId == widget.postId).toList();
        _isLoading = false;
      });

      if (found != null) {
        ForumRecommendationService().recordInteraction(
          postId: found.id,
          category: found.category,
          interactionType: 'view',
          userId: widget.user.id,
        );
      }
    }
  }

  @override
  void dispose() {
    _commentsSub?.cancel();
    _dwellStopwatch.stop();
    final dwellSec = _dwellStopwatch.elapsed.inSeconds;
    if (dwellSec >= 2) {
      ForumRecommendationService().recordInteraction(
        postId: widget.postId,
        category: _loadedPost?.category ?? 'General & Campus Life',
        interactionType: 'dwell',
        dwellSeconds: dwellSec,
        userId: widget.user.id,
      );
    }
    _commentController.dispose();
    _subReplyController.dispose();
    super.dispose();
  }

  /// Groups flat comment list into hierarchical root comments and sub-replies
  List<ForumComment> get _organizedComments {
    final Map<String, ForumComment> commentMap = {};
    for (var c in _loadedComments) {
      c.subReplies.clear();
      commentMap[c.id] = c;
    }

    final List<ForumComment> rootComments = [];
    for (var c in _loadedComments) {
      if (c.parentId != null && c.parentId!.isNotEmpty && commentMap.containsKey(c.parentId)) {
        commentMap[c.parentId]!.subReplies.add(c);
      } else {
        rootComments.add(c);
      }
    }
    // Sort root comments from new to previous based on current date time (newest first)
    rootComments.sort((a, b) {
      final dtA = DateTime.tryParse(a.date.replaceAll(' ', 'T')) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final dtB = DateTime.tryParse(b.date.replaceAll(' ', 'T')) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final cmp = dtB.compareTo(dtA);
      if (cmp != 0) return cmp;
      return b.id.compareTo(a.id);
    });
    return rootComments;
  }

  /// Displays an informative dialog when AI moderation detects sensitive or negative content in a reply
  void _showModerationWarningDialog(Map<String, dynamic> moderation) {
    final rawViolations = moderation['violations'];
    final List<Map<String, dynamic>> violations = [];
    if (rawViolations is List) {
      for (final v in rawViolations) {
        if (v is Map) {
          violations.add(Map<String, dynamic>.from(v));
        }
      }
    }
    final remarks = moderation['remarks']?.toString() ??
        'Sensitive or negative content detected in your reply. Please remove the flagged words before posting.';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
        contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Color(0xFFFEE2E2),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.gpp_bad_rounded, color: Color(0xFFDC2626), size: 28),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reply Blocked by AI',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                  Text(
                    'Sensitive or negative words detected',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline, color: Color(0xFFDC2626), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          remarks,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF7F1D1D),
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'FLAGGED CONTENT & DETAILS:',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 8),
                if (violations.isEmpty)
                  const Text('Sensitive content was detected in this reply.')
                else
                  ...violations.map((v) {
                    final field = v['field']?.toString() ?? 'Reply';
                    final category = v['category']?.toString() ?? 'Policy Violation';
                    final message = v['message']?.toString() ?? '';
                    final flaggedList = (v['flagged_words'] is List)
                        ? (v['flagged_words'] as List).map((e) => e.toString()).toList()
                        : <String>[];

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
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
                                  color: const Color(0xFF0F1F3D),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  field.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  category,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            message,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF334155),
                              height: 1.4,
                            ),
                          ),
                          if (flaggedList.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: flaggedList.map((word) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEE2E2),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: const Color(0xFFFCA5A5)),
                                  ),
                                  child: Text(
                                    '⚠️ $word',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFFDC2626),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0F1F3D),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Edit Reply', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Future<void> _submitComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty && _commentImages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a reply or attach an image.')),
      );
      return;
    }

    setState(() => _isSubmittingComment = true);

    // 1. Pre-check Reply Content with AI Moderation
    if (text.isNotEmpty) {
      final moderation = await ApiService.moderateForumPost(
        title: '',
        content: text,
      );

      if (moderation['is_safe'] == false) {
        if (mounted) {
          setState(() => _isSubmittingComment = false);
          _showModerationWarningDialog(moderation);
        }
        return;
      }
    }

    final post = _loadedPost;
    final currentUserId = widget.user.id.trim();
    final isPostAuthor = post != null && post.userId.isNotEmpty && post.userId == currentUserId;
    final isAnonymous = isPostAuthor ? false : _isAnon;
    final authorName = isAnonymous ? 'Anonymous' : widget.user.name;
    final imagesToSend = List<String>.from(_commentImages);

    // 2. Call API to persist in Firestore (real-time stream) and MySQL database
    final commentId = await FirebaseRealtimeService.addForumComment(
      postId: widget.postId,
      userId: currentUserId,
      content: text,
      authorName: authorName,
      isAnonymous: isAnonymous,
      images: imagesToSend,
      postAuthorId: post?.userId,
      postTitle: post?.title,
    );

    if (mounted) {
      setState(() {
        _isSubmittingComment = false;
        _commentImages.clear();
        if (commentId != null) {
          final nowStr = DateTime.now().toString().substring(0, 19);
          _loadedComments = _mergeCommentLists(_loadedComments, [
            ForumComment(
              id: commentId,
              postId: widget.postId,
              userId: widget.user.id,
              author: authorName,
              role: widget.user.role,
              body: text,
              date: nowStr,
              avatar: authorName.isNotEmpty ? authorName[0].toUpperCase() : 'U',
              anonymous: isAnonymous,
              images: imagesToSend,
            ),
          ]);
        }
      });

      if (commentId != null) {
        DeviceNotificationService().showForumNotification(
          notifId: 'comment_$commentId',
          title: '💬 Reply Posted on "${_loadedPost?.title ?? 'Forum'}"',
          body: 'Your reply has been published to the community forum.',
          bigText: 'Your comment: "$text"\n\nPublished in TAR UMT Community Forum.',
        );

        ForumRecommendationService().recordInteraction(
          postId: widget.postId,
          category: _loadedPost?.category ?? 'General & Campus Life',
          interactionType: 'reply',
          userId: widget.user.id,
        );

        if (widget.onAddComment != null) {
          widget.onAddComment!(widget.postId, text, isAnonymous);
        }

        _commentController.clear();
        FocusScope.of(context).unfocus();
        _fetchDetail(silent: true);

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Reply posted successfully'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to post reply. Please try again.')),
        );
      }
    }
  }

  Future<void> _submitSubReply(String parentCommentId) async {
    final text = _subReplyController.text.trim();
    if (text.isEmpty && _subReplyImages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a sub-reply or attach an image.')),
      );
      return;
    }

    setState(() => _isSubmittingSubReply = true);

    // 1. Pre-check Sub-Reply Content with AI Moderation
    if (text.isNotEmpty) {
      final moderation = await ApiService.moderateForumPost(
        title: '',
        content: text,
      );

      if (moderation['is_safe'] == false) {
        if (mounted) {
          setState(() => _isSubmittingSubReply = false);
          _showModerationWarningDialog(moderation);
        }
        return;
      }
    }

    final post = _loadedPost;
    final currentUserId = widget.user.id.trim();
    final isPostAuthor = post != null && post.userId.isNotEmpty && post.userId == currentUserId;
    final isAnonymous = isPostAuthor ? false : _isSubReplyAnon;
    final authorName = isAnonymous ? 'Anonymous' : widget.user.name;
    final imagesToSend = List<String>.from(_subReplyImages);

    final commentId = await FirebaseRealtimeService.addForumComment(
      postId: widget.postId,
      userId: currentUserId,
      content: text,
      parentId: parentCommentId,
      authorName: authorName,
      isAnonymous: isAnonymous,
      images: imagesToSend,
      postAuthorId: _loadedPost?.userId,
      postTitle: _loadedPost?.title,
    );

    if (mounted) {
      setState(() {
        _isSubmittingSubReply = false;
        _subReplyImages.clear();
        _activeReplyCommentId = null;
        _collapsedCommentIds.remove(parentCommentId);
        if (commentId != null) {
          final nowStr = DateTime.now().toString().substring(0, 19);
          _loadedComments = _mergeCommentLists(_loadedComments, [
            ForumComment(
              id: commentId,
              postId: widget.postId,
              parentId: parentCommentId,
              userId: widget.user.id,
              author: authorName,
              role: widget.user.role,
              body: text,
              date: nowStr,
              avatar: authorName.isNotEmpty ? authorName[0].toUpperCase() : 'U',
              anonymous: isAnonymous,
              images: imagesToSend,
            ),
          ]);
        }
      });

      if (commentId != null) {
        DeviceNotificationService().showForumNotification(
          notifId: 'comment_$commentId',
          title: '💬 Reply Posted on "${_loadedPost?.title ?? 'Forum'}"',
          body: 'Your reply has been published to the community forum.',
          bigText: 'Your comment: "$text"\n\nPublished in TAR UMT Community Forum.',
        );

        ForumRecommendationService().recordInteraction(
          postId: widget.postId,
          category: _loadedPost?.category ?? 'General & Campus Life',
          interactionType: 'reply',
          userId: widget.user.id,
        );

        _subReplyController.clear();
        FocusScope.of(context).unfocus();
        _fetchDetail(silent: true);

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Reply posted successfully'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to post reply. Please try again.')),
        );
      }
    }
  }

  Future<void> _confirmDeleteComment(String commentId) async {
    FocusScope.of(context).unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Reply'),
        content: const Text(
          'Are you sure you want to delete your reply?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() {
        _loadedComments.removeWhere((c) => c.id == commentId);
      });
      // Soft-delete in Firestore (status='deleted') & MySQL
      await FirebaseRealtimeService.updateCommentStatus(
        commentId: commentId,
        status: 'deleted',
        postId: widget.postId,
        userId: widget.user.id,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reply Deleted')),
        );
      }
      _fetchDetail();
    }
  }

  Future<void> _confirmDeletePost() async {
    FocusScope.of(context).unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Post'),
        content: const Text(
          'Are you sure you want to delete this discussion?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete Post'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      // 1. Soft-delete in MySQL (status='hidden')
      await ApiService.deleteForumPost(
        postId: widget.postId,
        userId: widget.user.id,
      );

      // 2. Soft-delete in Firestore (status='hidden') - triggers real-time removal
      await FirebaseRealtimeService.updatePostStatus(
        postId: widget.postId,
        status: 'hidden',
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Post Deleted'),
            backgroundColor: Color(0xFF0F1F3D),
          ),
        );
        widget.onBack();
      }
    }
  }

  Future<void> _handleToggleLike() async {
    if (_loadedPost == null) return;
    final currentLiked = _loadedPost!.isLiked;
    // Optimistic UI update
    setState(() {
      _loadedPost!.isLiked = !currentLiked;
      _loadedPost!.likeCount += _loadedPost!.isLiked ? 1 : -1;
      if (_loadedPost!.likeCount < 0) _loadedPost!.likeCount = 0;
    });

    final res = await FirebaseRealtimeService.togglePostLike(
      postId: widget.postId,
      userId: widget.user.id,
      userName: widget.user.name,
      postAuthorId: _loadedPost?.userId,
      postTitle: _loadedPost?.title,
    );
    if (res != null && mounted) {
      setState(() {
        _loadedPost!.isLiked = res['is_liked'] == true;
        _loadedPost!.likeCount = res['likes'] as int? ?? _loadedPost!.likeCount;
      });
    }

    if (widget.onToggleLike != null) {
      widget.onToggleLike!(widget.postId);
    }

    if (_loadedPost != null && _loadedPost!.isLiked) {
      ForumRecommendationService().recordInteraction(
        postId: widget.postId,
        category: _loadedPost!.category,
        interactionType: 'like',
        userId: widget.user.id,
      );
    }
  }

  Future<void> _handleToggleSave() async {
    if (_loadedPost == null) return;
    final currentSaved = _loadedPost!.isSaved;
    setState(() {
      _loadedPost!.isSaved = !currentSaved;
    });

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _loadedPost!.isSaved
              ? 'Post saved to bookmarks'
              : 'Post removed from bookmarks',
        ),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
      ),
    );

    final res = await ApiService.toggleForumPostSave(
      postId: widget.postId,
      userId: widget.user.id,
    );
    if (res != null && mounted) {
      setState(() {
        _loadedPost!.isSaved = res['is_saved'] == true;
      });
      if (_loadedPost!.isSaved) {
        ForumRecommendationService().recordInteraction(
          postId: widget.postId,
          category: _loadedPost!.category,
          interactionType: 'save',
          userId: widget.user.id,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (_isLoading) {
      content = const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(),
        ),
      );
    } else {
      final post = _loadedPost;
      if (post == null) {
        content = Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Post not found.'),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: widget.onBack,
                child: const Text('Back to Forum'),
              ),
            ],
          ),
        );
      } else {
        content = RefreshIndicator(
          onRefresh: _fetchDetail,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
            child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              // Top Actions: Back Button & Bookmark Button & Delete Button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('Back to Discussions'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF64748B),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                  Row(
                    children: [
                      // Delete Post Option (Visible to logged-in Author only)
                      if (_loadedPost != null &&
                          _loadedPost!.userId.replaceAll('student_', '').trim().toLowerCase() ==
                              widget.user.id.replaceAll('student_', '').trim().toLowerCase()) ...[
                        IconButton(
                          onPressed: _confirmDeletePost,
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Color(0xFFDC2626),
                            size: 22,
                          ),
                          tooltip: 'Delete post (status: hidden)',
                        ),
                        const SizedBox(width: 4),
                      ],
                      IconButton(
                        onPressed: _handleToggleSave,
                        icon: Icon(
                          _loadedPost?.isSaved == true
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          color: _loadedPost?.isSaved == true
                              ? widget.theme.primary
                              : const Color(0xFF64748B),
                          size: 22,
                        ),
                        tooltip: _loadedPost?.isSaved == true
                            ? 'Remove bookmark'
                            : 'Save post',
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Post Detail Main Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFD4C9B4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Tags & Metadata using responsive Wrap to completely prevent right overflow on mobile
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: widget.theme.primaryLight,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            post.category,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: widget.theme.primary,
                            ),
                          ),
                        ),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 10,
                          runSpacing: 4,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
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
                            Text(
                              post.date,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    Text(
                      post.title,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F1F3D),
                      ),
                    ),
                    const SizedBox(height: 12),

                    Text(
                      post.body,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF334155),
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Swipeable horizontal images gallery (left & right) showing full images
                    if (post.images != null && post.images!.isNotEmpty) ...[
                      SwipeableImageGallery(
                        key: ValueKey('post_gallery_${widget.postId}'),
                        images: post.images!,
                        height: 320,
                        fit: BoxFit.contain,
                        backgroundColor: const Color(0xFF0F172A),
                      ),
                      const SizedBox(height: 16),
                    ],

                    const Divider(height: 24, color: Color(0xFFF0EBE1)),

                    // Post Footer: Author & Like Button
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'By ${post.anonymous ? "Anonymous" : post.author}${post.faculty.isNotEmpty ? " (${post.faculty})" : ""}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF64748B),
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: _handleToggleLike,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: post.isLiked
                                  ? const Color(0xFFFFE4E6)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: post.isLiked
                                    ? const Color(0xFFE11D48)
                                    : const Color(0xFFD4C9B4),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  post.isLiked
                                      ? Icons.favorite
                                      : Icons.favorite_border,
                                  size: 16,
                                  color: post.isLiked
                                      ? const Color(0xFFE11D48)
                                      : const Color(0xFF64748B),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${post.likeCount}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: post.isLiked
                                        ? const Color(0xFFE11D48)
                                        : const Color(0xFF0F1F3D),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),

              // Replies Section Title & Counter
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Replies (${_loadedComments.length})',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F1F3D),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Main Reply Card - Responsive width fitting the screen size
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFD4C9B4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _commentController,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        hintText: 'Write a reply to the post...',
                        hintStyle: TextStyle(
                          fontSize: 14,
                          color: Color(0xFF94A3B8),
                        ),
                        border: InputBorder.none,
                      ),
                    ),
                    if (_commentImages.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 70,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _commentImages.length,
                          separatorBuilder: (context, index) => const SizedBox(width: 8),
                          itemBuilder: (ctx, idx) {
                            return Stack(
                              clipBehavior: Clip.none,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 70,
                                    height: 70,
                                    child: buildSafeImage(_commentImages[idx], fit: BoxFit.cover),
                                  ),
                                ),
                                Positioned(
                                  top: -4,
                                  right: -4,
                                  child: GestureDetector(
                                    onTap: () => _removeImage(idx, isSubReply: false),
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: const BoxDecoration(color: Color(0xFFDC2626), shape: BoxShape.circle),
                                      child: const Icon(Icons.close, size: 12, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    const Divider(height: 16, color: Color(0xFFF0EBE1)),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (post.userId.isNotEmpty && post.userId == widget.user.id)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: widget.theme.primary.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: widget.theme.primary.withValues(alpha: 0.25)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.stars, size: 14, color: widget.theme.primary),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Replying as Author',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: widget.theme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CustomFlipSwitch(
                                    value: _isAnon,
                                    onChanged: (val) => setState(() => _isAnon = val),
                                    activeColor: widget.theme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Post Anonymously',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            OutlinedButton.icon(
                              onPressed: _commentImages.length >= 9 ? null : () => _pickImages(isSubReply: false),
                              icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
                              label: Text(
                                _commentImages.isEmpty ? 'Photo (Max 9)' : '${_commentImages.length}/9 Photos',
                                style: const TextStyle(fontSize: 12),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: widget.theme.primary,
                                side: BorderSide(color: widget.theme.primary.withValues(alpha: 0.35)),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                              ),
                            ),
                          ],
                        ),
                        ElevatedButton(
                          onPressed: _isSubmittingComment ? null : _submitComment,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: widget.theme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          child: _isSubmittingComment
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text(
                                  'Reply',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Empty state when no comments
              if (_loadedComments.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFD4C9B4)),
                  ),
                  child: const Center(
                    child: Text(
                      'No replies yet. Be the first to share your thoughts!',
                      style: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                    ),
                  ),
                )
              else
                // Hierarchical Comments & Sub-Replies List
                ..._organizedComments.map((rootComment) {
                  return _buildCommentItem(rootComment);
                }),
            ],
          ),
        ),
      ),
    ),
  );
      }
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          widget.onBack();
        }
      },
      child: content,
    );
  }

  /// Builds a comment card (or nested sub-reply card) with responsive screen sizing and sub-reply capability
  Widget _buildCommentItem(ForumComment c, {bool isSubReply = false, String? parentAuthor}) {
    final post = _loadedPost;
    final isCommentByPostAuthor = post != null && post.userId.isNotEmpty && c.userId.isNotEmpty && c.userId == post.userId;
    final isMyComment = widget.user.id.isNotEmpty && c.userId.isNotEmpty && c.userId == widget.user.id;
    final isReplyingToThis = _activeReplyCommentId == c.id;

    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: isSubReply ? 8 : 12),
      padding: EdgeInsets.all(isSubReply ? 12 : 16),
      decoration: BoxDecoration(
        color: isSubReply ? const Color(0xFFFAFAF9) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isSubReply ? const Color(0xFFE2E8F0) : const Color(0xFFD4C9B4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Author + Badges + Date + Delete
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    c.author,
                    style: TextStyle(
                      fontSize: isSubReply ? 12 : 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F1F3D),
                    ),
                  ),
                  if (isCommentByPostAuthor)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: widget.theme.primary,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'Author',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  if (parentAuthor != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Replying to @$parentAuthor',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    c.date,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                  if (isMyComment) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => _confirmDeleteComment(c.id),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Icon(
                          Icons.delete_outline,
                          size: 14,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Body text
          if (c.body.trim().isNotEmpty)
            Text(
              c.body,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF475569),
                height: 1.4,
              ),
            ),
          if (c.images != null && c.images!.isNotEmpty) ...[
            if (c.body.trim().isNotEmpty) const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(c.images!.length, (cIdx) {
                return GestureDetector(
                  onTap: () {
                    openFullScreenImageViewer(
                      context,
                      images: c.images!,
                      initialIndex: cIdx,
                    );
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SizedBox(
                      width: 110,
                      height: 110,
                      child: buildSafeImage(c.images![cIdx], fit: BoxFit.cover),
                    ),
                  ),
                );
              }),
            ),
          ],
          const SizedBox(height: 8),

          // Sub-reply action button
          Row(
            children: [
              InkWell(
                onTap: () {
                  setState(() {
                    if (_activeReplyCommentId == c.id) {
                      _activeReplyCommentId = null;
                    } else {
                      _activeReplyCommentId = c.id;
                      _subReplyController.clear();
                    }
                  });
                },
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isReplyingToThis ? Icons.close : Icons.reply_rounded,
                        size: 14,
                        color: widget.theme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isReplyingToThis ? 'Cancel' : 'Reply',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: widget.theme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Dedicated Inline Sub-Reply Composer when activated
          if (isReplyingToThis) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: widget.theme.primary.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Replying to @${c.author}...',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: widget.theme.primary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => setState(() {
                          _activeReplyCommentId = null;
                        }),
                        child: const Icon(Icons.close, size: 14, color: Color(0xFF94A3B8)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _subReplyController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: 'Write a sub-reply to @${c.author}...',
                      hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                      ),
                    ),
                  ),
                  if (_subReplyImages.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 60,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _subReplyImages.length,
                        separatorBuilder: (context, index) => const SizedBox(width: 6),
                        itemBuilder: (ctx, idx) {
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: SizedBox(
                                  width: 60,
                                  height: 60,
                                  child: buildSafeImage(_subReplyImages[idx], fit: BoxFit.cover),
                                ),
                              ),
                              Positioned(
                                top: -3,
                                right: -3,
                                child: GestureDetector(
                                  onTap: () => _removeImage(idx, isSubReply: true),
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: const BoxDecoration(color: Color(0xFFDC2626), shape: BoxShape.circle),
                                    child: const Icon(Icons.close, size: 10, color: Colors.white),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (post != null && post.userId.isNotEmpty && post.userId == widget.user.id)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: widget.theme.primary.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: widget.theme.primary.withValues(alpha: 0.25)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.stars, size: 12, color: widget.theme.primary),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Replying as Author',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: widget.theme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CustomFlipSwitch(
                                  value: _isSubReplyAnon,
                                  onChanged: (val) => setState(() => _isSubReplyAnon = val),
                                  activeColor: widget.theme.primary,
                                ),
                                const SizedBox(width: 6),
                                const Text(
                                  'Anonymous',
                                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          OutlinedButton.icon(
                            onPressed: _subReplyImages.length >= 9 ? null : () => _pickImages(isSubReply: true),
                            icon: const Icon(Icons.add_photo_alternate_outlined, size: 14),
                            label: Text(
                              _subReplyImages.isEmpty ? 'Photo' : '${_subReplyImages.length}/9',
                              style: const TextStyle(fontSize: 11),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: widget.theme.primary,
                              side: BorderSide(color: widget.theme.primary.withValues(alpha: 0.35)),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () => setState(() {
                              _activeReplyCommentId = null;
                              _subReplyImages.clear();
                            }),
                            child: const Text('Cancel', style: TextStyle(fontSize: 12)),
                          ),
                          const SizedBox(width: 4),
                          ElevatedButton(
                            onPressed: _isSubmittingSubReply ? null : () => _submitSubReply(c.id),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: widget.theme.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                            ),
                            child: _isSubmittingSubReply
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Text('Reply', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          // Render Nested Sub-Replies (Expanded by default for immediate real-time visibility)
          if (c.subReplies.isNotEmpty) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: () {
                setState(() {
                  if (_collapsedCommentIds.contains(c.id)) {
                    _collapsedCommentIds.remove(c.id);
                  } else {
                    _collapsedCommentIds.add(c.id);
                  }
                });
              },
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 16,
                      height: 1.5,
                      color: const Color(0xFF94A3B8),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      !_collapsedCommentIds.contains(c.id)
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 16,
                      color: widget.theme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      !_collapsedCommentIds.contains(c.id)
                          ? 'Hide ${c.subReplies.length == 1 ? "1 reply" : "${c.subReplies.length} replies"}'
                          : 'View ${c.subReplies.length == 1 ? "1 reply" : "${c.subReplies.length} replies"}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: widget.theme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!_collapsedCommentIds.contains(c.id)) ...[
              const SizedBox(height: 8),
              Container(
                margin: const EdgeInsets.only(left: 12),
                padding: const EdgeInsets.only(left: 12),
                decoration: const BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: Color(0xFFCBD5E1),
                      width: 2.0,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: c.subReplies.map((sub) {
                    return _buildCommentItem(
                      sub,
                      isSubReply: true,
                      parentAuthor: c.author,
                    );
                  }).toList(),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
