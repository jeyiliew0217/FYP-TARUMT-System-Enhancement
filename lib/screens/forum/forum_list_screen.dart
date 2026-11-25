import 'dart:async';
import 'package:flutter/material.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/forum_models.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/firebase_realtime_service.dart';
import 'package:tarumt_portal_1/services/forum_recommendation_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/widgets/safe_image_widget.dart';

class ForumListScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;
  final List<ForumPost>? posts;
  final ValueChanged<String> onSelectPost;
  final VoidCallback onCreatePost;
  final String? initialCategory;
  final String? initialSearchQuery;
  final bool? initialShowSavedOnly;
  final ValueChanged<String>? onCategoryChanged;
  final ValueChanged<String>? onSearchChanged;
  final ValueChanged<bool>? onSavedOnlyChanged;

  const ForumListScreen({
    super.key,
    required this.user,
    required this.theme,
    this.posts,
    required this.onSelectPost,
    required this.onCreatePost,
    this.initialCategory,
    this.initialSearchQuery,
    this.initialShowSavedOnly,
    this.onCategoryChanged,
    this.onSearchChanged,
    this.onSavedOnlyChanged,
  });

  @override
  State<ForumListScreen> createState() => _ForumListScreenState();
}

class _ForumListScreenState extends State<ForumListScreen> {
  late String _selectedCategory;
  late String _searchQuery;
  late bool _showSavedOnly;
  bool _showMyPostsOnly = false;
  late final TextEditingController _searchController;
  List<ForumPost> _dbPosts = [];
  bool _isLoading = true;
  StreamSubscription<List<ForumPost>>? _postsSubscription;
  List<ForumNotificationItem> _notifications = [];
  StreamSubscription<List<ForumNotificationItem>>? _notifSubscription;
  final Set<String> _readNotifIds = {};
  StateSetter? _modalSetState;

  List<ForumNotificationItem> _dedupeNotifications(List<ForumNotificationItem> list) {
    final Map<String, ForumNotificationItem> map = {};
    for (final n in list) {
      final type = n.type.trim().toLowerCase();
      String titleNorm = n.postTitle.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase().trim();
      if (titleNorm.isEmpty || titleNorm == 'forumpost' || titleNorm == 'yourforumpost' || titleNorm == 'yourcomment') {
        titleNorm = n.postId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase().trim();
      }
      final sName = n.senderName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase().trim();
      final sUid = n.senderUserId.replaceAll('student_', '').replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase().trim();
      final sKey = (sName.isNotEmpty && sName != 'someone' && sName != 'user') ? sName : sUid;

      final cKey = n.content.replaceAll('📷', '').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
      final key = (type == 'like')
          ? 'like|$titleNorm|$sKey'
          : 'comment|$titleNorm|$sKey|$cKey';

      if (!map.containsKey(key)) {
        map[key] = n;
      } else {
        final existing = map[key]!;
        final mergedRead = existing.isRead || n.isRead || _readNotifIds.contains(n.id) || _readNotifIds.contains(existing.id);
        final preferNew = (n.id.startsWith('NC_') || n.id.startsWith('NL_')) &&
            !(existing.id.startsWith('NC_') || existing.id.startsWith('NL_'));
        final chosen = preferNew ? n : existing;
        final bestTitle = (n.postTitle.isNotEmpty && n.postTitle != 'Forum Post' && n.postTitle != 'Your forum post')
            ? n.postTitle
            : (existing.postTitle.isNotEmpty && existing.postTitle != 'Forum Post' ? existing.postTitle : chosen.postTitle);
        final bestSender = (n.senderName.isNotEmpty && n.senderName != 'Someone')
            ? n.senderName
            : (existing.senderName.isNotEmpty && existing.senderName != 'Someone' ? existing.senderName : chosen.senderName);
        final bestCreated = n.createdAt.compareTo(existing.createdAt) > 0 ? n.createdAt : existing.createdAt;

        map[key] = ForumNotificationItem(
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
    final res = map.values.toList();
    res.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return res;
  }

  int get _unreadCount => _dedupeNotifications(_notifications)
      .where((n) => !n.isRead && !_readNotifIds.contains(n.id))
      .length;

  @override
  void initState() {
    super.initState();
    _notifications = FirebaseRealtimeService.getCachedNotifications(widget.user.id);
    _selectedCategory = widget.initialCategory ?? 'For You';
    _searchQuery = widget.initialSearchQuery ?? '';
    _showSavedOnly = widget.initialShowSavedOnly ?? false;
    _searchController = TextEditingController(text: _searchQuery);
    ForumRecommendationService().initialize(widget.user.id);
    _listenToRealtimePosts();
    _listenToNotifications();
  }

  void _listenToNotifications() {
    _notifSubscription?.cancel();
    _notifSubscription = FirebaseRealtimeService.streamNotifications(widget.user.id).listen((notifs) {
      if (mounted) {
        final oldSig = _notifications.map((n) => '${n.id}:${n.isRead}').join(',');
        final newSig = notifs.map((n) => '${n.id}:${n.isRead}').join(',');
        if (oldSig != newSig) {
          setState(() {
            _notifications = notifs;
          });
          _modalSetState?.call(() {});
        }
      }
    });
  }

  @override
  void dispose() {
    _postsSubscription?.cancel();
    _notifSubscription?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Listen to real-time Cloud Firestore updates.
  /// When an admin marks a post as 'hidden', it automatically vanishes immediately without refresh!
  void _listenToRealtimePosts() {
    setState(() => _isLoading = true);
    _postsSubscription?.cancel();

    final isForYou = _selectedCategory == 'For You';
    _postsSubscription = FirebaseRealtimeService.streamForumPosts(
      category: isForYou ? null : _selectedCategory,
      userId: widget.user.id,
    ).listen((posts) {
      if (mounted) {
        if (posts.isNotEmpty) {
          setState(() {
            _dbPosts = isForYou ? ForumRecommendationService().rankPosts(posts) : posts;
            _isLoading = false;
          });
        } else {
          // If Firestore collection has no posts yet (e.g. fresh project), load from MySQL and auto-seed!
          _fetchPostsFallback();
        }
      }
    }, onError: (e) {
      debugPrint('Firestore forum stream fallback to MySQL: $e');
      _fetchPostsFallback();
    });
  }

  Future<void> _fetchPostsFallback() async {
    try {
      final isForYou = _selectedCategory == 'For You';
      final list = await ApiService.getForumPosts(
        category: isForYou ? null : _selectedCategory,
        userId: widget.user.id,
        sort: isForYou ? 'recommended' : null,
      );
      if (list.isNotEmpty && mounted) {
        final parsed = list
            .map((item) => ForumPost.fromJson(item as Map<String, dynamic>))
            .where((p) => p.status.toLowerCase() != 'hidden' && p.status.toLowerCase() != 'deleted')
            .toList();
        setState(() {
          _dbPosts = isForYou ? ForumRecommendationService().rankPosts(parsed) : parsed;
          _isLoading = false;
        });
        // Auto-seed into new Firestore collection in background
        FirebaseRealtimeService.syncForumPostsToFirestore(parsed);
        return;
      }
    } catch (e) {
      debugPrint('Error fetching forum posts from DB: $e');
    }

    if (mounted) {
      final fallback = (widget.posts ?? [])
          .where((p) => p.status.toLowerCase() != 'hidden' && p.status.toLowerCase() != 'deleted')
          .toList();
      setState(() {
        _dbPosts = _selectedCategory == 'For You'
            ? ForumRecommendationService().rankPosts(fallback)
            : fallback;
        _isLoading = false;
      });
    }
  }

  Future<void> _fetchPosts() async {
    _listenToRealtimePosts();
  }

  Future<void> _handleToggleLike(ForumPost post) async {
    final currentLiked = post.isLiked;
    setState(() {
      post.isLiked = !currentLiked;
      post.likeCount += post.isLiked ? 1 : -1;
      if (post.likeCount < 0) post.likeCount = 0;
    });

    final res = await FirebaseRealtimeService.togglePostLike(
      postId: post.id,
      userId: widget.user.id,
      userName: widget.user.name,
      postAuthorId: post.userId,
      postTitle: post.title,
    );
    if (res != null && mounted) {
      setState(() {
        post.isLiked = res['is_liked'] == true;
        post.likeCount = res['likes'] as int? ?? post.likeCount;
      });
      if (post.isLiked) {
        ForumRecommendationService().recordInteraction(
          postId: post.id,
          category: post.category,
          interactionType: 'like',
          userId: widget.user.id,
        );
        if (_selectedCategory == 'For You') {
          setState(() {
            _dbPosts = ForumRecommendationService().rankPosts(_dbPosts);
          });
        }
      }
    }
  }

  Future<void> _handleToggleSave(ForumPost post) async {
    final currentSaved = post.isSaved;
    setState(() {
      post.isSaved = !currentSaved;
    });

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          post.isSaved ? 'Post saved to bookmarks' : 'Post removed from saved',
        ),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
      ),
    );

    final res = await ApiService.toggleForumPostSave(
      postId: post.id,
      userId: widget.user.id,
    );
    if (res != null && mounted) {
      setState(() {
        post.isSaved = res['is_saved'] == true;
      });
      if (post.isSaved) {
        ForumRecommendationService().recordInteraction(
          postId: post.id,
          category: post.category,
          interactionType: 'save',
          userId: widget.user.id,
        );
        if (_selectedCategory == 'For You') {
          setState(() {
            _dbPosts = ForumRecommendationService().rankPosts(_dbPosts);
          });
        }
      }
    }
  }

  Future<void> _confirmDeletePost(ForumPost post) async {
    FocusScope.of(context).unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Post'),
        content: Text(
          'Are you sure you want to delete "${post.title}"?',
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
      // Immediately remove from UI list without waiting for refresh
      setState(() {
        _dbPosts.removeWhere((p) => p.id == post.id);
      });

      // 1. Soft-delete in MySQL (status='hidden')
      await ApiService.deleteForumPost(
        postId: post.id,
        userId: widget.user.id,
      );

      // 2. Soft-delete in Firestore (status='hidden') - triggers real-time stream removal
      await FirebaseRealtimeService.updatePostStatus(
        postId: post.id,
        status: 'hidden',
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Post Deleted'),
            backgroundColor: Color(0xFF0F1F3D),
          ),
        );
      }
    }
  }

  void _showNotificationsDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (dialogCtx, setModalState) {
            _modalSetState = setModalState;
            final displayList = _dedupeNotifications(_notifications);
            final activeUnreadCount = displayList
                .where((n) => !n.isRead && !_readNotifIds.contains(n.id))
                .length;

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(dialogCtx).size.height * 0.75,
                maxWidth: 600,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.notifications_active_rounded, color: Color(0xFF0F1F3D), size: 22),
                            const SizedBox(width: 8),
                            const Text(
                              'Forum Notifications',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F1F3D),
                              ),
                            ),
                            if (activeUnreadCount > 0) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '$activeUnreadCount new',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (activeUnreadCount > 0)
                          TextButton(
                            onPressed: () {
                              final allIds = displayList.map((n) => n.id).toList();
                              setModalState(() {
                                _readNotifIds.addAll(allIds);
                              });
                              setState(() {
                                _readNotifIds.addAll(allIds);
                              });
                              FirebaseRealtimeService.markAllNotificationsAsRead(
                                widget.user.id,
                                allIds,
                              );
                            },
                            child: const Text('Mark all read', style: TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                  ),
                  // Notification List
                  Flexible(
                    child: displayList.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: const [
                                Icon(Icons.notifications_none_rounded, size: 48, color: Color(0xFF94A3B8)),
                                SizedBox(height: 12),
                                Text(
                                  'No activity yet',
                                  style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'When people comment on or like your published posts, you will see it here in real-time.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: displayList.length,
                            separatorBuilder: (context, index) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                            itemBuilder: (itemCtx, i) {
                              final n = displayList[i];
                              final isItemRead = n.isRead || _readNotifIds.contains(n.id);
                              final isLike = n.type == 'like';
                              return InkWell(
                                onTap: () async {
                                  setModalState(() {
                                    _readNotifIds.add(n.id);
                                  });
                                  setState(() {
                                    _readNotifIds.add(n.id);
                                  });
                                  FirebaseRealtimeService.markNotificationAsRead(widget.user.id, n.id);

                                  // Pop modal bottom sheet smoothly first
                                  try {
                                    Navigator.of(sheetCtx).pop();
                                  } catch (_) {}

                                  // Wait for modal pop transition before switching page to prevent red flash!
                                  await Future.delayed(const Duration(milliseconds: 250));
                                  if (mounted && n.postId.isNotEmpty) {
                                    widget.onSelectPost(n.postId);
                                  }
                                },
                                child: Container(
                                  color: isItemRead ? Colors.white : const Color(0xFFFEF2F2),
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      CircleAvatar(
                                        radius: 18,
                                        backgroundColor: isLike ? const Color(0xFFFFE4E6) : const Color(0xFFE0F2FE),
                                        child: Icon(
                                          isLike ? Icons.favorite_rounded : Icons.chat_bubble_rounded,
                                          size: 16,
                                          color: isLike ? const Color(0xFFE11D48) : const Color(0xFF0284C7),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            RichText(
                                              text: TextSpan(
                                                style: const TextStyle(fontSize: 13, color: Color(0xFF1E293B)),
                                                children: [
                                                  TextSpan(
                                                    text: n.senderName,
                                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                                  ),
                                                  TextSpan(
                                                    text: isLike
                                                        ? ' liked your post '
                                                        : ' commented on your post ',
                                                  ),
                                                  TextSpan(
                                                    text: '"${n.postTitle}"',
                                                    style: const TextStyle(
                                                      fontStyle: FontStyle.italic,
                                                      fontWeight: FontWeight.w600,
                                                      color: Color(0xFF0F1F3D),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (!isLike && n.content.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                n.content,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: Color(0xFF64748B),
                                                ),
                                              ),
                                            ],
                                            const SizedBox(height: 6),
                                            Text(
                                              n.createdAt.length >= 16 ? n.createdAt.substring(0, 16) : n.createdAt,
                                              style: const TextStyle(
                                                fontSize: 10,
                                                color: Color(0xFF94A3B8),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (!isItemRead)
                                        Container(
                                          width: 8,
                                          height: 8,
                                          margin: const EdgeInsets.only(top: 6, left: 8),
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFDC2626),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      _modalSetState = null;
    });
  }

  bool _isAuthorOfPost(ForumPost p) {
    final uId = p.userId.trim().toLowerCase();
    final myId = widget.user.id.trim().toLowerCase();
    if (uId.isNotEmpty) {
      if (uId == myId || uId == 'student_$myId' || 'student_$uId' == myId) {
        return true;
      }
    }
    if (!p.anonymous && p.author.trim().isNotEmpty && widget.user.name.trim().isNotEmpty) {
      if (p.author.trim().toLowerCase() == widget.user.name.trim().toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final activePosts = _dbPosts.isNotEmpty ? _dbPosts : (widget.posts ?? []);
    var displayList = activePosts;
    if (_selectedCategory == 'For You') {
      displayList = ForumRecommendationService().rankPosts(activePosts);
    }

    final filtered = displayList.where((p) {
      if (_showSavedOnly && !p.isSaved) return false;
      if (_showMyPostsOnly) {
        if (!_isAuthorOfPost(p)) return false;
      } else {
        if (_selectedCategory != 'For You') {
          final matchCat = p.category.toLowerCase() == _selectedCategory.toLowerCase() ||
              p.category.toLowerCase().startsWith(_selectedCategory.toLowerCase()) ||
              _selectedCategory.toLowerCase().startsWith(p.category.toLowerCase());
          if (!matchCat) return false;
        }
      }
      final q = _searchQuery.toLowerCase();
      final matchSearch =
          p.title.toLowerCase().contains(q) || p.body.toLowerCase().contains(q);
      return matchSearch;
    }).toList();

    return RefreshIndicator(
      onRefresh: _fetchPosts,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(
          horizontal: MediaQuery.of(context).size.width < 500 ? 12 : 20,
          vertical: 20,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header & Create Button (Responsive for Phone & Tablet)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 600;

                    final titleWidget = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'CAMPUS COMMUNITY',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF94A3B8),
                            letterSpacing: 1,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Forum',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F1F3D),
                            letterSpacing: -0.5,
                          ),
                        ),
                      ],
                    );

                    final myPostsWidget = Tooltip(
                      message: _showMyPostsOnly
                          ? 'Showing your posts (tap to show all)'
                          : 'Filter to your posts',
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _showMyPostsOnly = !_showMyPostsOnly;
                            if (_showMyPostsOnly) _showSavedOnly = false;
                          });
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _showMyPostsOnly
                                ? widget.theme.primary
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _showMyPostsOnly
                                  ? widget.theme.primary
                                  : const Color(0xFFCBD5E1),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _showMyPostsOnly
                                    ? Icons.person_rounded
                                    : Icons.person_outline_rounded,
                                size: 15,
                                color: _showMyPostsOnly
                                    ? Colors.white
                                    : const Color(0xFF475569),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'My Posts (${activePosts.where((p) => _isAuthorOfPost(p)).length})',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: _showMyPostsOnly
                                      ? Colors.white
                                      : const Color(0xFF475569),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );

                    final actionIconsWidget = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Forum Activity Ring / Notification Bell Icon Button
                        Container(
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _unreadCount > 0
                                  ? widget.theme.primary
                                  : const Color(0xFFD4C9B4),
                            ),
                          ),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              IconButton(
                                onPressed: _showNotificationsDialog,
                                icon: Icon(
                                  _unreadCount > 0
                                      ? Icons.notifications_active_rounded
                                      : Icons.notifications_outlined,
                                  color: _unreadCount > 0
                                      ? widget.theme.primary
                                      : const Color(0xFF64748B),
                                  size: 20,
                                ),
                                tooltip: 'Forum Notifications (Replies & Likes)',
                              ),
                              if (_unreadCount > 0)
                                Positioned(
                                  top: 3,
                                  right: 3,
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFDC2626),
                                      shape: BoxShape.circle,
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 16,
                                      minHeight: 16,
                                    ),
                                    child: Text(
                                      _unreadCount > 9 ? '9+' : '$_unreadCount',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),

                        // Saved Posts Toggle Icon Button (Replaces refresh icon)
                        Container(
                          decoration: BoxDecoration(
                            color: _showSavedOnly
                                ? widget.theme.primaryLight
                                : Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _showSavedOnly
                                  ? widget.theme.primary
                                  : const Color(0xFFD4C9B4),
                            ),
                          ),
                          child: IconButton(
                            onPressed: () {
                              setState(() {
                                _showSavedOnly = !_showSavedOnly;
                                if (_showSavedOnly) _showMyPostsOnly = false;
                              });
                              widget.onSavedOnlyChanged?.call(_showSavedOnly);
                            },
                            icon: Icon(
                              _showSavedOnly
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              color: _showSavedOnly
                                  ? widget.theme.primary
                                  : const Color(0xFF64748B),
                              size: 20,
                            ),
                            tooltip: _showSavedOnly
                                ? 'Showing saved posts (tap to show all)'
                                : 'Show saved posts',
                          ),
                        ),
                      ],
                    );

                    final createButtonWidget = ElevatedButton.icon(
                      onPressed: widget.onCreatePost,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Create Post'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: widget.theme.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    );

                    if (isCompact) {
                      // Compact Phone Layout: 2 responsive rows, never overflows
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              titleWidget,
                              actionIconsWidget,
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              myPostsWidget,
                              createButtonWidget,
                            ],
                          ),
                        ],
                      );
                    }

                    // Tablet / Desktop Layout: Single spacious horizontal row
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            titleWidget,
                            const SizedBox(width: 14),
                            myPostsWidget,
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            actionIconsWidget,
                            const SizedBox(width: 10),
                            createButtonWidget,
                          ],
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 20),

                // Search Bar
                TextField(
                  controller: _searchController,
                  onChanged: (val) {
                    setState(() => _searchQuery = val);
                    widget.onSearchChanged?.call(val);
                  },
                  decoration: InputDecoration(
                    hintText: 'Search discussions...',
                    prefixIcon: const Icon(Icons.search, color: Color(0xFF94A3B8)),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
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
                      borderSide: BorderSide(
                        color: widget.theme.primary,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Category Filter Chips
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: kForumCategories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final cat = kForumCategories[idx];
                      final isSelected = _selectedCategory == cat;
                      final isForYou = cat == 'For You';

                      if (isForYou) {
                        return GestureDetector(
                          onTap: () {
                            setState(() => _selectedCategory = cat);
                            widget.onCategoryChanged?.call(cat);
                            _fetchPosts();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              gradient: isSelected
                                  ? const LinearGradient(
                                      colors: [Color(0xFFD97706), Color(0xFFF59E0B)],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    )
                                  : null,
                              color: isSelected ? null : const Color(0xFFFFFBEB),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFFD97706)
                                    : const Color(0xFFFDE68A),
                                width: 1.2,
                              ),
                              boxShadow: isSelected
                                  ? [
                                      BoxShadow(
                                        color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                                        blurRadius: 6,
                                        offset: const Offset(0, 2),
                                      ),
                                    ]
                                  : null,
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.auto_awesome,
                                  size: 13,
                                  color: isSelected ? Colors.white : const Color(0xFFD97706),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  cat,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: isSelected ? Colors.white : const Color(0xFFB45309),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      return GestureDetector(
                        onTap: () {
                          setState(() => _selectedCategory = cat);
                          widget.onCategoryChanged?.call(cat);
                          _fetchPosts();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? widget.theme.primary
                                : Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isSelected
                                  ? widget.theme.primary
                                  : const Color(0xFFD4C9B4),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            cat,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isSelected
                                  ? Colors.white
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 18),

                // Saved Posts Filter Indicator Banner
                if (_showSavedOnly) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: widget.theme.primaryLight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: widget.theme.primary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.bookmark_rounded,
                          size: 16,
                          color: widget.theme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Showing Saved Posts (${filtered.length})',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: widget.theme.primary,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () {
                            setState(() => _showSavedOnly = false);
                            widget.onSavedOnlyChanged?.call(false);
                          },
                          child: Text(
                            'Show All',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: widget.theme.primary,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                if (_isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(40),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else ...[
                  // Forum Post Cards Grid (Styled like Lost & Found)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 340,
                      mainAxisExtent: 390,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, idx) {
                      final post = filtered[idx];
                      return Card(
                        key: ValueKey('post_card_${post.id}'),
                        margin: EdgeInsets.zero,
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: Color(0xFFD4C9B4)),
                        ),
                        clipBehavior: Clip.antiAlias,
                        elevation: 0,
                        child: InkWell(
                          onTap: () => widget.onSelectPost(post.id),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Top Image or Placeholder Banner
                              if (post.images != null && post.images!.isNotEmpty)
                                Stack(
                                  children: [
                                    SizedBox(
                                      height: 140,
                                      width: double.infinity,
                                      child: buildSafeImage(
                                        post.images!.first,
                                        key: ValueKey('post_img_${post.id}'),
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                    if (post.images!.length > 1)
                                      Positioned(
                                        top: 8,
                                        right: 8,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black
                                                .withValues(alpha: 0.6),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.photo_library,
                                                size: 11,
                                                color: Colors.white,
                                              ),
                                              const SizedBox(width: 3),
                                              Text(
                                                '${post.images!.length}',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                )
                              else
                                Container(
                                  height: 140,
                                  color: const Color(0xFFFAF8F5),
                                  alignment: Alignment.center,
                                  child: const Icon(
                                    Icons.forum_outlined,
                                    color: Color(0xFF94A3B8),
                                    size: 36,
                                  ),
                                ),

                              // Post Details
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Category & Pinned & Date
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Flexible(
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (post.pinned) ...[
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: const Color(
                                                        0xFFFEF3C7),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                  ),
                                                  child: const Text(
                                                    'PINNED',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color:
                                                          Color(0xFF92400E),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                              ],
                                              Flexible(
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: const Color(
                                                        0xFFEDE6D6),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                  ),
                                                  child: Text(
                                                    post.category,
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color:
                                                          Color(0xFF0F1F3D),
                                                    ),
                                                    maxLines: 1,
                                                    overflow: TextOverflow
                                                        .ellipsis,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          post.date.length >= 10
                                              ? post.date.substring(0, 10)
                                              : post.date,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF94A3B8),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),

                                    // Title ONLY (no body snippet)
                                    Text(
                                      post.title,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0F1F3D),
                                        height: 1.25,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),

                                    // AI Recommendation Match Badge
                                    if (post.matchPercentage != null &&
                                        _selectedCategory == 'For You') ...[
                                      const SizedBox(height: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFFBEB),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(
                                            color: const Color(0xFFFDE68A),
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.auto_awesome,
                                              size: 11,
                                              color: Color(0xFFD97706),
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                '${post.matchPercentage}% Match • ${post.recommendationReason ?? "Recommended"}',
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFF92400E),
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                    const Spacer(),

                                    const Divider(
                                      height: 1,
                                      color: Color(0xFFF0EBE1),
                                    ),
                                    const SizedBox(height: 6),

                                    // Author
                                    Text(
                                      '👤 Author: ${post.anonymous ? "Anonymous" : post.author}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF475569),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 3),

                                    // Date
                                    Text(
                                      '📅 Date: ${post.date.length >= 10 ? post.date.substring(0, 10) : post.date}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF475569),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 6),

                                    // Metrics Row with Clickable Like & Clickable Save
                                    Row(
                                      children: [
                                        // Clickable Like Button
                                        InkWell(
                                          onTap: () => _handleToggleLike(post),
                                          borderRadius: BorderRadius.circular(4),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 2,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  post.isLiked
                                                      ? Icons.favorite
                                                      : Icons.favorite_border,
                                                  size: 14,
                                                  color: post.isLiked
                                                      ? const Color(0xFFE11D48)
                                                      : const Color(0xFF94A3B8),
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  '${post.likeCount}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: post.isLiked
                                                        ? const Color(0xFFE11D48)
                                                        : const Color(0xFF94A3B8),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),

                                        // Replies Count
                                        const Icon(
                                          Icons.chat_bubble_outline,
                                          size: 13,
                                          color: Color(0xFF94A3B8),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${post.replies}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF94A3B8),
                                          ),
                                        ),
                                        const SizedBox(width: 10),

                                        // Views Count
                                        const Icon(
                                          Icons.remove_red_eye_outlined,
                                          size: 13,
                                          color: Color(0xFF94A3B8),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${post.views}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF94A3B8),
                                          ),
                                        ),

                                        const Spacer(),

                                        // Delete Post Button (only the logged-in author can delete their own post)
                                        if (post.userId.replaceAll('student_', '').trim().toLowerCase() ==
                                            widget.user.id.replaceAll('student_', '').trim().toLowerCase()) ...[
                                          Tooltip(
                                            message: 'Delete post',
                                            child: InkWell(
                                              onTap: () => _confirmDeletePost(post),
                                              borderRadius: BorderRadius.circular(4),
                                              child: const Padding(
                                                padding: EdgeInsets.all(3),
                                                child: Icon(
                                                  Icons.delete_outline_rounded,
                                                  size: 18,
                                                  color: Color(0xFFEF4444),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                        ],

                                        // Clickable Save/Bookmark Button
                                        InkWell(
                                          onTap: () => _handleToggleSave(post),
                                          borderRadius: BorderRadius.circular(4),
                                          child: Padding(
                                            padding: const EdgeInsets.all(3),
                                            child: Icon(
                                              post.isSaved
                                                  ? Icons.bookmark_rounded
                                                  : Icons.bookmark_border_rounded,
                                              size: 18,
                                              color: post.isSaved
                                                  ? widget.theme.primary
                                                  : const Color(0xFF94A3B8),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          ),
                        ),
                      );
                    },
                  ),

                  if (filtered.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(40),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFD4C9B4)),
                      ),
                      child: Center(
                        child: Text(
                          _showSavedOnly
                              ? 'No saved posts found.\nTap the bookmark icon on any post to save it for quick access.'
                              : 'No forum discussions found.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 15,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
