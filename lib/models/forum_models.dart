import 'package:tarumt_portal_1/models/app_user.dart';

const List<String> kForumCategories = [
  'For You',
  'Announcements',
  'Academic',
  'Assignments & Coursework',
  'Final Year Project (FYP)',
  'Study Groups',
  'General & Campus Life',
  'Events & Student Activities',
  'Careers & Internships',
];

const List<String> kForumPostCategories = [
  'Announcements',
  'Academic',
  'Assignments & Coursework',
  'Final Year Project (FYP)',
  'Study Groups',
  'General & Campus Life',
  'Events & Student Activities',
  'Careers & Internships',
];

/// Categories selectable by normal students and staff when creating a post
/// ('Announcements' is restricted to official campus administration)
const List<String> kStudentStaffForumCategories = [
  'Academic',
  'Assignments & Coursework',
  'Final Year Project (FYP)',
  'Study Groups',
  'General & Campus Life',
  'Events & Student Activities',
  'Careers & Internships',
];

class ForumPost {
  final String id;
  final String userId;
  final String title;
  final String body;
  final String author;
  final UserRole role;
  final String faculty;
  final String category;
  final String date;
  int replies;
  int views;
  final bool pinned;
  final List<String>? images;
  int likeCount;
  final bool anonymous;
  bool isLiked;
  bool isSaved;
  double? recommendationScore;
  int? matchPercentage;
  String? recommendationReason;
  final String status;

  ForumPost({
    required this.id,
    this.userId = '',
    required this.title,
    required this.body,
    required this.author,
    required this.role,
    required this.faculty,
    required this.category,
    required this.date,
    required this.replies,
    required this.views,
    this.pinned = false,
    this.images,
    required this.likeCount,
    this.anonymous = false,
    this.isLiked = false,
    this.isSaved = false,
    this.recommendationScore,
    this.matchPercentage,
    this.recommendationReason,
    this.status = 'active',
  });

  static String normalizeCategory(String? raw) {
    final cat = (raw ?? '').trim();
    if (cat.isEmpty) return 'General & Campus Life';
    if (cat == 'Announcement') return 'Announcements';
    if (cat == 'General' || cat == 'Campus Life') return 'General & Campus Life';
    if (cat == 'Events' || cat == 'Clubs & Societies') return 'Events & Student Activities';
    if (cat == 'Academic & Courses') return 'Academic';
    if (kForumPostCategories.contains(cat)) return cat;
    for (final valid in kForumPostCategories) {
      if (valid.toLowerCase() == cat.toLowerCase()) return valid;
    }
    return 'General & Campus Life';
  }

  factory ForumPost.fromJson(Map<String, dynamic> json) {
    final List<String> imageUrls = [];
    final rawImages = (json['images'] ?? json['image_urls']) as List<dynamic>?;
    if (rawImages != null) {
      for (final img in rawImages) {
        if (img is Map) {
          final u = img['image_url']?.toString() ?? img['url']?.toString() ?? '';
          if (u.isNotEmpty) imageUrls.add(u);
        } else if (img != null) {
          final u = img.toString();
          if (u.isNotEmpty) imageUrls.add(u);
        }
      }
    }

    final singleImg = json['image_url']?.toString() ?? json['imageUrl']?.toString();
    if (singleImg != null && singleImg.isNotEmpty && !imageUrls.contains(singleImg)) {
      imageUrls.add(singleImg);
    }

    final isAnon = json['is_anonymous'] == 1 ||
        json['is_anonymous'] == true ||
        json['is_anonymous'] == '1' ||
        json['isAnonymous'] == true ||
        json['isAnonymous'] == 1 ||
        json['isAnonymous'] == '1';
    final rawAuthor = json['author_name']?.toString() ??
        json['authorName']?.toString() ??
        json['author']?.toString() ??
        json['user_name']?.toString() ??
        json['userName']?.toString() ??
        'Unknown';

    final postId = json['post_id']?.toString() ?? json['postId']?.toString() ?? json['id']?.toString() ?? '';
    final userId = json['user_id']?.toString() ?? json['userId']?.toString() ?? '';
    final title = json['title']?.toString() ?? '';
    final body = json['content']?.toString() ?? json['body']?.toString() ?? json['text']?.toString() ?? '';
    final rawCat = json['category']?.toString();
    final category = ForumPost.normalizeCategory(rawCat);
    final status = json['status']?.toString() ?? 'active';
    final date = json['created_at']?.toString() ?? json['createdAt']?.toString() ?? json['timestamp']?.toString() ?? '';
    final replies = int.tryParse(json['comments_count']?.toString() ?? json['commentsCount']?.toString() ?? json['replies']?.toString() ?? '0') ?? 0;
    final views = int.tryParse(json['views']?.toString() ?? '0') ?? 0;
    final likes = int.tryParse(json['likes']?.toString() ?? json['like_count']?.toString() ?? json['likesCount']?.toString() ?? '0') ?? 0;

    return ForumPost(
      id: postId,
      userId: userId,
      title: title,
      body: body,
      author: isAnon ? 'Anonymous' : rawAuthor,
      role: UserRole.student,
      faculty: isAnon ? '' : (json['faculty']?.toString() ?? ''),
      category: category,
      date: date,
      replies: replies,
      views: views,
      pinned: false,
      images: imageUrls.isNotEmpty ? imageUrls : null,
      likeCount: likes,
      anonymous: isAnon,
      isLiked: json['is_liked'] == true || json['is_liked'] == 1 || json['is_liked'] == '1' || json['isLiked'] == true,
      isSaved: json['is_saved'] == true || json['is_saved'] == 1 || json['is_saved'] == '1' || json['isSaved'] == true,
      recommendationScore: (json['recommendation_score'] != null)
          ? double.tryParse(json['recommendation_score'].toString())
          : null,
      matchPercentage: (json['match_percentage'] != null)
          ? int.tryParse(json['match_percentage'].toString())
          : null,
      recommendationReason: json['recommendation_reason']?.toString(),
      status: status,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'post_id': id,
      'user_id': userId,
      'title': title,
      'content': body,
      'author_name': author,
      'faculty': faculty,
      'category': category,
      'created_at': date,
      'comments_count': replies,
      'views': views,
      'likes': likeCount,
      'is_anonymous': anonymous,
      'images': images ?? [],
      'status': status,
    };
  }
}

class ForumComment {
  final String id;
  final String postId;
  final String? parentId;
  final String userId;
  final String author;
  final UserRole role;
  final String body;
  final String date;
  final String avatar;
  final bool anonymous;
  final List<String>? images;
  final List<ForumComment> subReplies;

  ForumComment({
    required this.id,
    required this.postId,
    this.parentId,
    this.userId = '',
    required this.author,
    required this.role,
    required this.body,
    required this.date,
    required this.avatar,
    this.anonymous = false,
    this.images,
    List<ForumComment>? subReplies,
  }) : subReplies = subReplies ?? [];

  factory ForumComment.fromJson(Map<String, dynamic> json) {
    final List<String> imageUrls = [];
    final rawImages = (json['images'] ?? json['image_urls']) as List<dynamic>?;
    if (rawImages != null) {
      for (final img in rawImages) {
        if (img is Map) {
          final u = img['image_url']?.toString() ?? img['url']?.toString() ?? '';
          if (u.isNotEmpty) imageUrls.add(u);
        } else if (img != null) {
          final u = img.toString();
          if (u.isNotEmpty) imageUrls.add(u);
        }
      }
    }

    final singleImg = json['image_url']?.toString() ?? json['imageUrl']?.toString();
    if (singleImg != null && singleImg.isNotEmpty && !imageUrls.contains(singleImg)) {
      imageUrls.add(singleImg);
    }

    final isAnon = json['is_anonymous'] == 1 ||
        json['is_anonymous'] == true ||
        json['is_anonymous'] == '1' ||
        json['isAnonymous'] == true ||
        json['isAnonymous'] == 1 ||
        json['isAnonymous'] == '1';

    final rawAuthor = json['author_name']?.toString() ??
        json['authorName']?.toString() ??
        json['author']?.toString() ??
        json['user_name']?.toString() ??
        json['userName']?.toString() ??
        json['name']?.toString() ??
        'Unknown';
    final displayAuthor = isAnon ? 'Anonymous' : rawAuthor;
    final parent = json['parent_id']?.toString() ?? json['parentId']?.toString();

    final rawSubs = (json['sub_replies'] ?? json['subReplies']) as List<dynamic>?;
    final parsedSubs = rawSubs != null
        ? rawSubs.map((s) => ForumComment.fromJson(s as Map<String, dynamic>)).toList()
        : <ForumComment>[];

    final commentId = json['comment_id']?.toString() ??
        json['commentId']?.toString() ??
        json['id']?.toString() ??
        '';

    final postId = json['post_id']?.toString() ??
        json['postId']?.toString() ??
        '';

    final content = json['content']?.toString() ??
        json['comment']?.toString() ??
        json['comment_text']?.toString() ??
        json['commentText']?.toString() ??
        json['text']?.toString() ??
        json['body']?.toString() ??
        '';

    final createdAt = json['created_at']?.toString() ??
        json['createdAt']?.toString() ??
        json['timestamp']?.toString() ??
        '';

    return ForumComment(
      id: commentId,
      postId: postId,
      parentId: (parent != null && parent.isNotEmpty && parent != 'null') ? parent : null,
      userId: json['user_id']?.toString() ?? json['userId']?.toString() ?? '',
      author: displayAuthor,
      role: UserRole.student,
      body: content,
      date: createdAt,
      avatar: isAnon ? '?' : (rawAuthor.isNotEmpty ? rawAuthor[0].toUpperCase() : '?'),
      anonymous: isAnon,
      images: imageUrls.isNotEmpty ? imageUrls : null,
      subReplies: parsedSubs,
    );
  }
}

class ForumNotificationItem {
  final String id;
  final String targetUserId;
  final String senderUserId;
  final String senderName;
  final String postId;
  final String postTitle;
  final String type; // 'comment', 'like', 'reply'
  final String content;
  final bool isRead;
  final String createdAt;

  ForumNotificationItem({
    required this.id,
    required this.targetUserId,
    required this.senderUserId,
    required this.senderName,
    required this.postId,
    required this.postTitle,
    required this.type,
    required this.content,
    this.isRead = false,
    required this.createdAt,
  });

  factory ForumNotificationItem.fromJson(Map<String, dynamic> json) {
    return ForumNotificationItem(
      id: json['id']?.toString() ?? json['notification_id']?.toString() ?? '',
      targetUserId: json['target_user_id']?.toString() ?? json['targetUserId']?.toString() ?? '',
      senderUserId: json['sender_user_id']?.toString() ?? json['senderUserId']?.toString() ?? '',
      senderName: json['sender_name']?.toString() ?? json['senderName']?.toString() ?? 'Someone',
      postId: json['post_id']?.toString() ?? json['postId']?.toString() ?? '',
      postTitle: json['post_title']?.toString() ?? json['postTitle']?.toString() ?? 'Forum Post',
      type: json['type']?.toString() ?? 'comment',
      content: json['content']?.toString() ?? '',
      isRead: json['is_read'] == true || json['is_read'] == 1 || json['is_read'] == '1' || json['isRead'] == true,
      createdAt: json['created_at']?.toString() ?? json['createdAt']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'target_user_id': targetUserId,
      'sender_user_id': senderUserId,
      'sender_name': senderName,
      'post_id': postId,
      'post_title': postTitle,
      'type': type,
      'content': content,
      'is_read': isRead,
      'created_at': createdAt,
    };
  }
}
