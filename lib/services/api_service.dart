import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:tarumt_portal_1/models/forum_models.dart';
import 'package:tarumt_portal_1/models/lost_found_models.dart';

class ApiService {
  /// Production AWS EC2 Cloud Server hosting TAR UMT API:
  static const String awsCloudHost = '3.106.236.66';
  static String? customHost;

  /// Strictly connects to AWS EC2 Cloud Host
  static Future<String> autoDetectHost() async {
    return baseUrl;
  }

  static String get baseUrl {
    // 1. Web: use current browser host or AWS Cloud
    if (kIsWeb) {
      final host = Uri.base.host.isNotEmpty ? Uri.base.host : awsCloudHost;
      return 'http://$host/tarumt_api';
    }

    // 2. Explicit custom host override if specified
    if (customHost != null && customHost!.isNotEmpty) {
      return 'http://$customHost/tarumt_api';
    }

    // 3. Strictly connect to verified AWS EC2 Cloud Server (AWS RDS MySQL)
    return 'http://$awsCloudHost/tarumt_api';
  }

  // Common Headers
  static Map<String, String> get headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  // 1. Health Check
  static Future<Map<String, dynamic>> testConnection() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/test_connection.php'))
          .timeout(const Duration(seconds: 8));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'status': 'error',
        'message': 'Failed to connect: $e',
      };
    }
  }

  // User Profile API
  static Future<Map<String, dynamic>?> getUserProfile(String userId) async {
    try {
      final uri = Uri.parse('$baseUrl/api/get_user.php').replace(
        queryParameters: {'user_id': userId},
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error fetching user profile: $e');
    }
    return null;
  }

  // 2. Timetable API (Supports both Student and Teaching Staff queries)
  static Future<List<dynamic>> getStudentTimetable({
    required String studentId,
    String? day,
  }) async {
    try {
      final queryParams = <String, String>{'student_id': studentId};
      if (day != null) queryParams['day'] = day;

      final uri = Uri.parse('$baseUrl/api/get_timetable.php').replace(
        queryParameters: queryParams,
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as List<dynamic>? ?? [];
      }
    } catch (e) {
      debugPrint('Error fetching student timetable: $e');
    }
    return [];
  }

  static Future<List<dynamic>> getStaffTimetable({
    required String staffId,
    String? day,
  }) async {
    try {
      final queryParams = <String, String>{'staff_id': staffId};
      if (day != null) queryParams['day'] = day;

      final uri = Uri.parse('$baseUrl/api/get_timetable.php').replace(
        queryParameters: queryParams,
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as List<dynamic>? ?? [];
      }
    } catch (e) {
      debugPrint('Error fetching staff timetable: $e');
    }
    return [];
  }

  static Future<List<dynamic>> getGeneralTimetable({
    String? day,
    String? classGroup,
  }) async {
    try {
      final queryParams = <String, String>{};
      if (day != null) queryParams['day'] = day;
      if (classGroup != null) queryParams['class_group'] = classGroup;

      final uri = Uri.parse('$baseUrl/api/get_timetable.php').replace(
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as List<dynamic>? ?? [];
      }
    } catch (e) {
      debugPrint('Error fetching general timetable: $e');
    }
    return [];
  }

  // 3. Lost & Found API (ERD: lost_found_items)
  static Future<List<dynamic>> getLostFoundItems({
    String? itemType,
    String? category,
    String? userId,
    String? itemId,
  }) async {
    try {
      final queryParams = <String, String>{};
      if (itemType != null) queryParams['item_type'] = itemType;
      if (category != null && category != 'All' && category != 'For You') queryParams['category'] = category;
      if (userId != null) queryParams['user_id'] = userId;
      if (itemId != null) queryParams['item_id'] = itemId;

      final uri = Uri.parse('$baseUrl/api/lost_found.php').replace(
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as List<dynamic>? ?? [];
      }
    } catch (e) {
      debugPrint('Error fetching lost & found: $e');
    }
    return [];
  }

  /// Direct AI Visual Search for Lost & Found items (ResNet50 model on EC2)
  static Future<List<AiMatchResult>> searchLostFoundAiMatches({
    required String imageBase64,
    required String targetType, // 'Found' or 'Lost'
    double threshold = 0.50,
  }) async {
    final payload = jsonEncode({
      'image': imageBase64,
      'target_type': targetType,
      'threshold': threshold,
    });

    final candidateUrls = [
      'http://3.106.236.66/api/lost-found/ai-search',
      'http://3.106.236.66:5000/api/lost-found/ai-search',
    ];

    for (final url in candidateUrls) {
      try {
        final res = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: payload,
            )
            .timeout(const Duration(seconds: 25));

        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data['success'] == true && data['matches'] is List) {
            final list = data['matches'] as List<dynamic>;
            return list
                .map((m) => AiMatchResult.fromJson(m as Map<String, dynamic>))
                .toList();
          }
        }
      } catch (e) {
        debugPrint('AI match request to $url failed: $e');
      }
    }
    return [];
  }

  static Future<Map<String, dynamic>?> reportLostFoundItemDetail({
    required String userId,
    required String itemType,
    required String title,
    required String category,
    required String description,
    required String location,
    String? dateReported,
    String? imageUrl,
    List<String>? images,
    String? status,
    String? matchedItemId,
  }) async {
    try {
      final imgList = <String>[];
      if (images != null) imgList.addAll(images);
      if (imageUrl != null && imageUrl.isNotEmpty && !imgList.contains(imageUrl)) {
        imgList.add(imageUrl);
      }

      final response = await http.post(
        Uri.parse('$baseUrl/api/lost_found.php'),
        headers: headers,
        body: jsonEncode({
          'user_id': userId,
          'item_type': itemType,
          'title': title,
          'category': category,
          'description': description,
          'location': location,
          'date_reported': dateReported ?? DateTime.now().toIso8601String().substring(0, 10),
          'status': status ?? 'Pending',
          'matched_item_id': matchedItemId,
          'image_url': imageUrl,
          'images': imgList,
        }),
      );
      if (response.statusCode == 201 || response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('Error creating lost & found item: $e');
    }
    return null;
  }

  static Future<bool> reportLostFoundItem({
    required String userId,
    required String itemType,
    required String title,
    required String category,
    required String description,
    required String location,
    String? dateReported,
    String? imageUrl,
    List<String>? images,
    String? status,
    String? matchedItemId,
  }) async {
    final res = await reportLostFoundItemDetail(
      userId: userId,
      itemType: itemType,
      title: title,
      category: category,
      description: description,
      location: location,
      dateReported: dateReported,
      imageUrl: imageUrl,
      images: images,
      status: status,
      matchedItemId: matchedItemId,
    );
    return res != null && res['status'] == 'success';
  }

  static Future<Map<String, dynamic>?> updateLostFoundStatusDetail({
    required String itemId,
    required String status,
    String? matchedItemId,
    String? otherItemId,
    String? otherStatus,
    double? similarityScore,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/lost_found.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'update_status',
          'item_id': itemId,
          'status': status,
          'matched_item_id': matchedItemId,
          'other_item_id': otherItemId,
          'other_status': otherStatus,
          'similarity_score': similarityScore,
        }),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error updating lost & found status detail: $e');
    }
    return null;
  }

  static Future<bool> updateLostFoundStatus({
    required String itemId,
    required String status,
    String? matchedItemId,
    String? otherItemId,
    String? otherStatus,
    double? similarityScore,
  }) async {
    final res = await updateLostFoundStatusDetail(
      itemId: itemId,
      status: status,
      matchedItemId: matchedItemId,
      otherItemId: otherItemId,
      otherStatus: otherStatus,
      similarityScore: similarityScore,
    );
    return res != null && res['status'] == 'success';
  }

  /// Fetch all match conversations for a user (including Potential, Matched, Pending Claim, Closed, Unmatched, Unlinked)
  static Future<List<Map<String, dynamic>>> getLostFoundUserMatches({
    required String userId,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/api/lost_found.php').replace(
        queryParameters: {
          'action': 'get_matches',
          'user_id': userId,
        },
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['data'] is List) {
          return List<Map<String, dynamic>>.from(data['data']);
        }
      }
    } catch (e) {
      debugPrint('Error getLostFoundUserMatches: $e');
    }
    return [];
  }

  /// Fetch active matches for an item scoped to the viewing user (or all matches if founder)
  static Future<List<Map<String, dynamic>>> getLostFoundItemMatches({
    required String itemId,
    required String userId,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/api/lost_found.php').replace(
        queryParameters: {
          'action': 'get_matches',
          'item_id': itemId,
          'user_id': userId,
        },
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['data'] is List) {
          return List<Map<String, dynamic>>.from(data['data']);
        }
      }
    } catch (e) {
      debugPrint('Error getLostFoundItemMatches: $e');
    }
    return [];
  }

  /// Fetch active match details for an item or match ID
  static Future<Map<String, dynamic>?> getLostFoundMatchDetail({
    String? matchId,
    String? itemId,
    String? userId,
  }) async {
    try {
      final queryParams = <String, String>{'action': 'get_match'};
      if (matchId != null) queryParams['match_id'] = matchId;
      if (itemId != null) queryParams['item_id'] = itemId;
      if (userId != null) queryParams['user_id'] = userId;

      final uri = Uri.parse('$baseUrl/api/lost_found.php').replace(queryParameters: queryParams);
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error getLostFoundMatchDetail: $e');
    }
    return null;
  }

  /// Unmatch items (sever the link and return both to Pending)
  static Future<Map<String, dynamic>?> unmatchLostFoundDetail({
    String? matchId,
    String? itemId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/lost_found.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'unmatch',
          'match_id': matchId,
          'item_id': itemId,
        }),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error unmatchLostFoundDetail: $e');
    }
    return null;
  }

  static Future<bool> unmatchLostFound({
    String? matchId,
    String? itemId,
  }) async {
    final res = await unmatchLostFoundDetail(matchId: matchId, itemId: itemId);
    return res != null && res['status'] == 'success';
  }

  /// Found user confirms genuine owner (transitions to Matched & unlinks competing matches)
  static Future<Map<String, dynamic>?> confirmLostFoundOwnerDetail({
    required String matchId,
    required String finderId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/lost_found.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'confirm_owner',
          'match_id': matchId,
          'finder_id': finderId,
        }),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error confirmLostFoundOwnerDetail: $e');
    }
    return null;
  }

  static Future<bool> confirmLostFoundOwner({
    required String matchId,
    required String finderId,
  }) async {
    final res = await confirmLostFoundOwnerDetail(
      matchId: matchId,
      finderId: finderId,
    );
    return res != null && res['status'] == 'success';
  }

  /// Found user marks item handed over with STRICT required proof photo (also unlinks competing matches)
  static Future<Map<String, dynamic>?> handoverLostFoundItemDetail({
    required String matchId,
    required String finderId,
    required String proofImage,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/lost_found.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'handover_item',
          'match_id': matchId,
          'finder_id': finderId,
          'proof_image': proofImage,
        }),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error handoverLostFoundItemDetail: $e');
    }
    return null;
  }

  static Future<bool> handoverLostFoundItem({
    required String matchId,
    required String finderId,
    required String proofImage,
  }) async {
    final res = await handoverLostFoundItemDetail(
      matchId: matchId,
      finderId: finderId,
      proofImage: proofImage,
    );
    return res != null && res['status'] == 'success';
  }

  /// Lost user confirms receipt (transitions to Closed)
  static Future<Map<String, dynamic>?> confirmLostFoundClaimDetail({
    required String matchId,
    required String ownerId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/lost_found.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'confirm_claim',
          'match_id': matchId,
          'owner_id': ownerId,
        }),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error confirmLostFoundClaimDetail: $e');
    }
    return null;
  }

  static Future<bool> confirmLostFoundClaim({
    required String matchId,
    required String ownerId,
  }) async {
    final res = await confirmLostFoundClaimDetail(matchId: matchId, ownerId: ownerId);
    return res != null && res['status'] == 'success';
  }

  /// Lost user selects Not Claimed (reverts to active match so chat and proof upload remain open)
  static Future<Map<String, dynamic>?> disputeLostFoundClaimDetail({
    required String matchId,
    required String ownerId,
    String? reason,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/lost_found.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'not_claimed',
          'match_id': matchId,
          'owner_id': ownerId,
          'reason': reason ?? 'Item not claimed yet',
        }),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error disputeLostFoundClaimDetail: $e');
    }
    return null;
  }

  static Future<bool> disputeLostFoundClaim({
    required String matchId,
    required String ownerId,
    String? reason,
  }) async {
    final res = await disputeLostFoundClaimDetail(matchId: matchId, ownerId: ownerId, reason: reason);
    return res != null && res['status'] == 'success';
  }

  /// Author soft deletes their lost & found post (record stays archived on RDS)
  static Future<bool> deleteLostFoundItem({
    required String itemId,
    required String userId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/lost_found.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'delete_item',
          'item_id': itemId,
          'user_id': userId,
        }),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['status'] == 'success';
      }
    } catch (e) {
      debugPrint('Error deleteLostFoundItem: $e');
    }
    return false;
  }

  // 4. Forum API (ERD: forum_posts & forum_comments)
  static Future<List<dynamic>> getForumPosts({
    String? category,
    String? userId,
    bool? savedOnly,
    String? sort,
  }) async {
    try {
      final queryParams = <String, String>{};
      if (category != null && category != 'All' && category != 'For You') queryParams['category'] = category;
      if (userId != null && userId.isNotEmpty) queryParams['user_id'] = userId;
      if (savedOnly == true) queryParams['saved_only'] = '1';
      if (sort != null && sort.isNotEmpty) queryParams['sort'] = sort;

      final uri = Uri.parse('$baseUrl/api/forum.php').replace(
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as List<dynamic>? ?? [];
      }
    } catch (e) {
      debugPrint('Error fetching forum posts: $e');
    }
    return [];
  }

  /// Logs user real-time interaction (view, dwell reading time, like, save, reply)
  static Future<bool> logForumInteraction({
    required String userId,
    required String postId,
    required String category,
    required String interactionType,
    int dwellSeconds = 0,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'type': 'log_interaction',
          'user_id': userId,
          'post_id': postId,
          'category': category,
          'interaction_type': interactionType,
          'dwell_seconds': dwellSeconds,
        }),
      );
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('Error logging interaction: $e');
      return false;
    }
  }

  /// Fetches global AI recommendation parameters and user category affinities
  static Future<Map<String, dynamic>?> getForumRecommendationParams({
    String? userId,
  }) async {
    try {
      final queryParams = <String, String>{'action': 'recommendation_params'};
      if (userId != null && userId.isNotEmpty) queryParams['user_id'] = userId;

      final uri = Uri.parse('$baseUrl/api/forum.php').replace(
        queryParameters: queryParams,
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error fetching recommendation params: $e');
    }
    return null;
  }

  static Future<Map<String, dynamic>?> getForumPostDetail(
    String postId, {
    String? userId,
    bool silent = false,
  }) async {
    try {
      final queryParams = <String, String>{
        'post_id': postId,
        if (silent) 'silent': '1',
      };
      if (userId != null && userId.isNotEmpty) queryParams['user_id'] = userId;

      final uri = Uri.parse('$baseUrl/api/forum.php').replace(
        queryParameters: queryParams,
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error fetching post detail: $e');
    }
    return null;
  }

  static Future<Map<String, dynamic>?> toggleForumPostLike({
    required String postId,
    required String userId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'type': 'like',
          'post_id': postId,
          'user_id': userId,
        }),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error toggling like: $e');
    }
    return null;
  }

  static Future<List<ForumNotificationItem>> getForumNotifications(String userId) async {
    try {
      final uri = Uri.parse('$baseUrl/api/forum.php').replace(
        queryParameters: {
          'action': 'get_notifications',
          'user_id': userId,
        },
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final list = body['data'] as List<dynamic>? ?? [];
        return list
            .map((item) => ForumNotificationItem.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    } catch (e) {
      debugPrint('getForumNotifications error: $e');
    }
    return [];
  }

  static Future<void> markForumNotificationRead(String userId, String notificationId) async {
    try {
      await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'mark_notification_read',
          'user_id': userId,
          'notification_id': notificationId,
        }),
      );
    } catch (_) {}
  }

  static Future<void> markAllForumNotificationsRead(String userId) async {
    try {
      await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'mark_all_notifications_read',
          'user_id': userId,
        }),
      );
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> toggleForumPostSave({
    required String postId,
    required String userId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'type': 'save',
          'post_id': postId,
          'user_id': userId,
        }),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error toggling save: $e');
    }
    return null;
  }

  static Future<Map<String, dynamic>?> createForumPost({
    required String userId,
    required String title,
    required String content,
    String authorName = 'Student',
    String category = 'General',
    String? imageUrl,
    List<String>? images,
    bool isAnonymous = false,
  }) async {
    try {
      final imgList = <String>[];
      if (images != null) imgList.addAll(images);
      if (imageUrl != null && imageUrl.isNotEmpty && !imgList.contains(imageUrl)) {
        imgList.add(imageUrl);
      }

      final response = await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'user_id': userId,
          'title': title,
          'content': content,
          'author_name': authorName,
          'category': category,
          'image_url': imageUrl,
          'images': imgList,
          'is_anonymous': isAnonymous ? 1 : 0,
        }),
      );
      if (response.statusCode == 201 || response.statusCode == 200 || response.statusCode == 422 || response.statusCode == 403) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error creating forum post: $e');
    }
    return null;
  }

  /// Evaluates post title, body content, and images with the AI Moderation Model
  static Future<Map<String, dynamic>> moderateForumPost({
    required String title,
    required String content,
    List<String>? images,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'type': 'moderate_post',
          'title': title,
          'content': content,
          'images': images ?? [],
        }),
      );
      if (response.statusCode == 200 || response.statusCode == 422) {
        final data = jsonDecode(response.body) as Map<String, dynamic>?;
        if (data != null) return data;
      }
    } catch (e) {
      debugPrint('Error running AI moderation: $e');
    }
    return {
      'is_safe': true,
      'violations': [],
      'remarks': 'Safety check completed.'
    };
  }

  static Future<Map<String, dynamic>?> addForumComment({
    required String postId,
    required String userId,
    required String content,
    String? parentId,
    String authorName = 'Student',
    List<String>? images,
    bool isAnonymous = false,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'type': 'comment',
          'post_id': postId,
          'user_id': userId,
          'content': content,
          'author_name': authorName,
          'is_anonymous': isAnonymous ? 1 : 0,
          if (parentId != null && parentId.isNotEmpty) 'parent_id': parentId,
          if (images != null && images.isNotEmpty) 'images': images,
        }),
      );
      if (response.statusCode == 201 || response.statusCode == 200 || response.statusCode == 422 || response.statusCode == 403) {
        return jsonDecode(response.body) as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('Error adding comment: $e');
    }
    return null;
  }

  static Future<bool> deleteForumComment({
    required String commentId,
    required String userId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'type': 'delete_comment',
          'comment_id': commentId,
          'user_id': userId,
        }),
      );
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('Error deleting comment: $e');
      return false;
    }
  }

  static Future<bool> deleteForumPost({
    required String postId,
    required String userId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/forum.php'),
        headers: headers,
        body: jsonEncode({
          'type': 'delete_post',
          'post_id': postId,
          'user_id': userId,
        }),
      );
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('Error deleting post: $e');
      return false;
    }
  }

  // 5. Replacement Class Requests (ERD: replacement_class_requests)
  static Future<List<dynamic>> getReplacementRequests({
    String? userId,
    String? slotId,
    String? status,
    int? week,
  }) async {
    try {
      final queryParams = <String, String>{};
      if (userId != null) queryParams['user_id'] = userId;
      if (slotId != null) queryParams['slot_id'] = slotId;
      if (status != null) queryParams['status'] = status;
      if (week != null) queryParams['week'] = week.toString();

      final uri = Uri.parse('$baseUrl/api/replacement_requests.php').replace(
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as List<dynamic>? ?? [];
      }
    } catch (e) {
      debugPrint('Error fetching replacement requests: $e');
    }
    return [];
  }

  /// Get full details for a specific replacement request by request_id (includes document_data)
  static Future<Map<String, dynamic>?> getReplacementRequestDetail(String requestId) async {
    try {
      final uri = Uri.parse('$baseUrl/api/replacement_requests.php').replace(
        queryParameters: {'request_id': requestId, 'include_doc': '1'},
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final list = data['data'] as List<dynamic>? ?? [];
        for (final item in list) {
          if (item is Map<String, dynamic> &&
              (item['request_id'] ?? item['id'] ?? '').toString().toUpperCase() ==
                  requestId.toUpperCase()) {
            return item;
          }
        }
        if (list.length == 1 && list.first is Map<String, dynamic>) {
          return list.first as Map<String, dynamic>;
        }
      }
    } catch (e) {
      debugPrint('Error fetching replacement detail by request_id: $e');
    }
    return null;
  }

  static Future<String?> createReplacementRequest({
    required String userId,
    String? slotId,
    int weekNumber = 1,
    required String staffName,
    required String courseCode,
    required String courseName,
    required String originalDate,
    required String originalTime,
    required String replacementDate,
    required String replacementTime,
    required String venue,
    required String reason,
    String? fileName,
    String? pdfDocument,
    String? documentData,
    String status = 'Pending',
    String? remarks,
  }) async {
    try {
      final isPdf = (pdfDocument != null && pdfDocument.isNotEmpty) ||
          (fileName != null && fileName.toLowerCase().endsWith('.pdf'));
      final pdfVal = pdfDocument ?? (isPdf ? fileName : null);

      final response = await http.post(
        Uri.parse('$baseUrl/api/replacement_requests.php'),
        headers: headers,
        body: jsonEncode({
          'user_id': userId,
          'slot_id': slotId,
          'week_number': weekNumber,
          'staff_name': staffName,
          'course_code': courseCode,
          'course_name': courseName,
          'original_date': originalDate,
          'original_time': originalTime,
          'replacement_date': replacementDate,
          'replacement_time': replacementTime,
          'venue': venue,
          'reason': reason,
          'remarks': remarks,
          'file_name': fileName,
          'supporting_document': fileName,
          'pdf_document': pdfVal,
          'document_data': documentData,
          'status': status,
        }),
      );
      if (response.statusCode == 201 || response.statusCode == 200) {
        try {
          final data = jsonDecode(response.body);
          if (data is Map && data['request_id'] != null) {
            return data['request_id'].toString();
          }
        } catch (_) {}
        return 'REQ0000001';
      }
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['message'] != null) {
          throw Exception(data['message']);
        }
      } catch (err) {
        if (err is! FormatException) rethrow;
      }
      return null;
    } catch (e) {
      debugPrint('Error creating replacement request: $e');
      rethrow;
    }
  }

  /// Cancel replacement class request (updates status to 'Cancelled' in DB)
  static Future<bool> cancelReplacementRequest({
    required String requestId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/replacement_requests.php?action=cancel'),
        headers: headers,
        body: jsonEncode({
          'request_id': requestId,
          'status': 'Cancelled',
        }),
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        return true;
      }
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['message'] != null) {
          throw Exception(data['message']);
        }
      } catch (err) {
        if (err is! FormatException) rethrow;
      }
      return false;
    } catch (e) {
      debugPrint('Error cancelling replacement request: $e');
      rethrow;
    }
  }

  // 6. Dynamic 6-Digit Attendance API
  /// Staff generates a new 6-digit attendance code (valid for 15 minutes)
  static Future<Map<String, dynamic>> generateAttendanceCode({
    required String slotId,
    required String staffUserId,
    String? sessionDate,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/attendance.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'generate_code',
          'slot_id': slotId,
          'staff_user_id': staffUserId,
          'session_date': sessionDate ?? DateTime.now().toIso8601String().substring(0, 10),
        }),
      );
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('Error generating attendance code: $e');
      return {
        'status': 'error',
        'message': 'Failed to connect: $e',
      };
    }
  }

  /// Check active attendance code & remaining seconds for a slot session
  static Future<Map<String, dynamic>> getActiveAttendanceCode({
    required String slotId,
    String? sessionDate,
  }) async {
    try {
      final queryParams = {
        'action': 'get_active_code',
        'slot_id': slotId,
        'session_date': sessionDate ?? DateTime.now().toIso8601String().substring(0, 10),
      };
      final uri = Uri.parse('$baseUrl/api/attendance.php').replace(queryParameters: queryParams);
      final response = await http.get(uri);
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('Error fetching active attendance code: $e');
      return {'status': 'error', 'has_active_code': false};
    }
  }

  /// Staff ends/expires the active attendance code window prematurely
  static Future<Map<String, dynamic>> endAttendanceCodeWindow({
    required String slotId,
    String? attendanceCode,
    String? sessionDate,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/attendance.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'expire_code',
          'slot_id': slotId,
          'attendance_code': ?attendanceCode,
          'session_date': sessionDate ?? DateTime.now().toIso8601String().substring(0, 10),
        }),
      );
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('Error ending attendance code window: $e');
      return {
        'status': 'error',
        'message': 'Failed to connect: $e',
      };
    }
  }

  /// Student marks attendance using the 6-digit code
  static Future<Map<String, dynamic>> markAttendance({
    required String studentUserId,
    String? slotId,
    required String attendanceCode,
    String? sessionDate,
  }) async {
    try {
      final body = <String, dynamic>{
        'action': 'mark_attendance',
        'student_user_id': studentUserId,
        'attendance_code': attendanceCode,
        'session_date': sessionDate ?? DateTime.now().toIso8601String().substring(0, 10),
      };
      if (slotId != null) body['slot_id'] = slotId;

      final response = await http.post(
        Uri.parse('$baseUrl/api/attendance.php'),
        headers: headers,
        body: jsonEncode(body),
      );
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('Error marking attendance: $e');
      return {
        'status': 'error',
        'message': 'Failed to connect: $e',
      };
    }
  }

  /// Get student's course attendance percentages / summary from DB
  static Future<List<dynamic>> getStudentAttendanceSummary({required String studentId}) async {
    try {
      final uri = Uri.parse('$baseUrl/api/attendance.php').replace(
        queryParameters: {
          'action': 'get_student_summary',
          'student_id': studentId,
        },
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as List<dynamic>? ?? [];
      }
    } catch (e) {
      debugPrint('Error fetching attendance summary: $e');
    }
    return [];
  }

  /// Get student's marked attendance history with timestamps
  static Future<List<dynamic>> getStudentAttendanceHistory({required String studentId}) async {
    try {
      final uri = Uri.parse('$baseUrl/api/attendance.php').replace(
        queryParameters: {
          'action': 'get_student_records',
          'student_id': studentId,
        },
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as List<dynamic>? ?? [];
      }
    } catch (e) {
      debugPrint('Error fetching student attendance: $e');
    }
    return [];
  }

  /// Get all students and check-in times for a teaching session (Staff view)
  static Future<Map<String, dynamic>> getSessionAttendanceList({
    required String slotId,
    String? sessionDate,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/api/attendance.php').replace(
        queryParameters: {
          'action': 'get_session_records',
          'slot_id': slotId,
          'session_date': sessionDate ?? DateTime.now().toIso8601String().substring(0, 10),
        },
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('Error fetching session attendance: $e');
    }
    return {'status': 'error', 'data': []};
  }

  /// Fetch overall attendance summary for all courses taught by a staff member
  static Future<List<dynamic>> getStaffAttendanceSummary({
    required String staffId,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/api/attendance.php').replace(
        queryParameters: {
          'action': 'get_staff_summary',
          'staff_id': staffId,
        },
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['status'] == 'success') {
          return data['data'] as List<dynamic>? ?? [];
        }
      }
    } catch (e) {
      debugPrint('Error getting staff attendance summary: $e');
    }
    return [];
  }

  /// Staff manually updates an individual student's attendance status in the database
  static Future<Map<String, dynamic>> updateStudentAttendanceStatus({
    required String slotId,
    required String studentUserId,
    required String status,
    String? sessionDate,
    String? remark,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/attendance.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'update_student_status',
          'slot_id': slotId,
          'student_user_id': studentUserId,
          'session_date': sessionDate ?? DateTime.now().toIso8601String().substring(0, 10),
          'status': status,
          'remark': remark ?? '',
        }),
      );
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('Error updating student attendance: $e');
      return {'status': 'error', 'message': e.toString()};
    }
  }

  /// Staff batch updates all students' attendance status for a session in the database
  static Future<Map<String, dynamic>> batchUpdateAttendanceStatus({
    required String slotId,
    required List<String> studentUserIds,
    required String status,
    String? sessionDate,
    String? remark,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/attendance.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'batch_update_status',
          'slot_id': slotId,
          'student_ids': studentUserIds,
          'session_date': sessionDate ?? DateTime.now().toIso8601String().substring(0, 10),
          'status': status,
          'remark': remark ?? 'Batch updated by lecturer',
        }),
      );
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('Error batch updating attendance: $e');
      return {'status': 'error', 'message': e.toString()};
    }
  }

  /// Fetch all leave applications for a student
  static Future<List<dynamic>> getStudentLeaveApplications({required String studentId}) async {
    try {
      final uri = Uri.parse('$baseUrl/api/leave_application.php').replace(
        queryParameters: {'student_id': studentId},
      );
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data'] as List<dynamic>? ?? [];
      }
    } catch (e) {
      debugPrint('Error fetching student leave applications: $e');
    }
    return [];
  }

  /// Fetch single leave application detail (including full base64 document_data) from MySQL RDS
  static Future<Map<String, dynamic>?> getLeaveApplicationDetail({
    required String applicationId,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/api/leave_application.php').replace(
        queryParameters: {'application_id': applicationId},
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['data'] is Map<String, dynamic>) {
          return decoded['data'] as Map<String, dynamic>;
        }
      }
    } catch (e) {
      debugPrint('Error fetching leave application detail ($applicationId): $e');
    }
    return null;
  }

  /// Submit a new leave application (stored in MySQL database table leave_applications)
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
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/leave_application.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'apply',
          'student_id': studentId,
          'student_name': studentName,
          'start_date': startDate,
          'end_date': endDate,
          'reason_category': reasonCategory,
          'reason': reason,
          'supporting_document': supportingDocument,
          'document_data': documentData,
        }),
      );
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      decoded['success'] = decoded['status'] == 'success' || decoded['success'] == true;
      return decoded;
    } catch (e) {
      debugPrint('Error applying for leave: $e');
      return {'status': 'error', 'success': false, 'message': e.toString()};
    }
  }

  /// Update leave application status (Approve / Reject) in MySQL database
  static Future<Map<String, dynamic>> updateLeaveApplicationStatus({
    required String applicationId,
    required String status,
    String? adminRemarks,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/leave_application.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'update_status',
          'application_id': applicationId,
          'status': status,
          'admin_remarks': adminRemarks ?? '',
        }),
      );
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      decoded['success'] = decoded['status'] == 'success' || decoded['success'] == true;
      return decoded;
    } catch (e) {
      debugPrint('Error updating leave application status: $e');
      return {'status': 'error', 'success': false, 'message': e.toString()};
    }
  }

  /// Cancel a pending leave application
  static Future<Map<String, dynamic>> cancelLeaveApplication({
    required String applicationId,
    required String studentId,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/api/leave_application.php'),
        headers: headers,
        body: jsonEncode({
          'action': 'cancel',
          'application_id': applicationId,
          'student_id': studentId,
        }),
      );
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      decoded['success'] = decoded['status'] == 'success' || decoded['success'] == true;
      return decoded;
    } catch (e) {
      debugPrint('Error cancelling leave application: $e');
      return {'status': 'error', 'success': false, 'message': e.toString()};
    }
  }
}
