import 'package:flutter/material.dart';

const List<String> kLostCategories = [
  'Personal Belongings',
  'Electronics',
  'Academic Supplies',
  'Keys & Cards',
  'Clothing & Accessories',
  'Others',
];

enum LostItemType { lost, found }

// LostStatus: 'Pending' | 'Potential Match' | 'Found'
// FoundStatus: 'Pending' | 'Potential Owner Match' | 'Returned'

class LostItem {
  final String id;
  final LostItemType type;
  final String title;
  final String description;
  final String location;
  final String date;
  final String contact;
  final String author;
  final String category;
  final List<String>? images;
  final String? userId;
  String status; // 'Pending', 'Potential Match', 'Potential Owner Match', 'Matched', 'Pending Claim', 'Closed'
  String? matchedItemId;
  String? matchId;
  String? matchStatus;
  String? proofImage;
  final String? userRole;
  final bool? postedByAdmin;
  final DateTime? createdAt;
  final String? createdAtStr;
  final DateTime? updatedAt;

  LostItem({
    required this.id,
    this.userId,
    this.userRole,
    this.postedByAdmin,
    required this.type,
    required this.title,
    required this.description,
    required this.location,
    required this.date,
    required this.contact,
    required this.author,
    required this.category,
    this.images,
    required String status,
    this.matchedItemId,
    this.matchId,
    this.matchStatus,
    this.proofImage,
    this.createdAt,
    this.createdAtStr,
    this.updatedAt,
  }) : status = (status == 'Potential Owner Match' ? 'Potential Match' : status);

  factory LostItem.fromJson(Map<String, dynamic> json) {
    final rawImages = json['images'] as List<dynamic>?;
    final imageUrls = rawImages
        ?.map((img) {
          if (img is Map) {
            return img['image_url']?.toString() ?? '';
          }
          return img?.toString() ?? '';
        })
        .where((url) => url.isNotEmpty)
        .toList();

    final singleImg = json['image_url']?.toString();
    if (singleImg != null && singleImg.isNotEmpty && (imageUrls == null || !imageUrls.contains(singleImg))) {
      imageUrls?.add(singleImg);
    }

    final typeStr = json['item_type']?.toString().toLowerCase() ?? 'lost';
    final itemType = typeStr == 'found' ? LostItemType.found : LostItemType.lost;

    DateTime? parsedCreated;
    final rawCreated = json['created_at']?.toString() ?? json['date_reported']?.toString();
    if (rawCreated != null && rawCreated.isNotEmpty) {
      parsedCreated = DateTime.tryParse(rawCreated);
    }

    DateTime? parsedUpdated;
    final rawUpdated = json['match_updated_at']?.toString() ??
        json['updated_at']?.toString() ??
        json['match_created_at']?.toString() ??
        json['created_at']?.toString();
    if (rawUpdated != null && rawUpdated.isNotEmpty) {
      parsedUpdated = DateTime.tryParse(rawUpdated);
    }

    return LostItem(
      id: json['item_id']?.toString() ?? json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? json['userId']?.toString(),
      type: itemType,
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      date: json['date_reported']?.toString() ?? '',
      contact: (json['contact'] != null && json['contact'].toString().isNotEmpty)
          ? json['contact'].toString()
          : (json['user_email'] != null && json['user_email'].toString().isNotEmpty)
              ? json['user_email'].toString()
              : (json['email'] != null && json['email'].toString().isNotEmpty)
                  ? json['email'].toString()
                  : (json['user_id'] != null && json['user_id'].toString().isNotEmpty)
                      ? (json['user_id'].toString().contains('@')
                          ? json['user_id'].toString()
                          : '${json['user_id']}@student.tarc.edu.my')
                      : '',
      author: json['author_name']?.toString() ?? json['user_id']?.toString() ?? 'Student',
      category: json['category']?.toString() ?? 'Personal Belongings',
      images: (imageUrls != null && imageUrls.isNotEmpty) ? imageUrls : null,
      status: json['status']?.toString() ?? 'Pending',
      matchedItemId: json['matched_item_id']?.toString(),
      matchId: json['match_id']?.toString(),
      matchStatus: json['match_status']?.toString(),
      proofImage: json['match_proof_image']?.toString() ?? json['proof_image']?.toString(),
      userRole: json['user_role']?.toString() ?? json['role']?.toString(),
      postedByAdmin: json['posted_by_admin'] == true || json['is_admin'] == true,
      createdAt: parsedCreated,
      createdAtStr: rawCreated,
      updatedAt: parsedUpdated ?? parsedCreated,
    );
  }

  /// Formatted date and time string in 'YYYY-MM-DD HH:MM:SS' format
  String get formattedDateTime {
    if (createdAtStr != null && createdAtStr!.trim().isNotEmpty) {
      final s = createdAtStr!.trim().replaceAll('T', ' ').split('.').first;
      if (RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$').hasMatch(s)) {
        return s;
      }
    }
    if (createdAt != null) {
      final y = createdAt!.year.toString().padLeft(4, '0');
      final m = createdAt!.month.toString().padLeft(2, '0');
      final d = createdAt!.day.toString().padLeft(2, '0');
      final hh = createdAt!.hour.toString().padLeft(2, '0');
      final mm = createdAt!.minute.toString().padLeft(2, '0');
      final ss = createdAt!.second.toString().padLeft(2, '0');
      return '$y-$m-$d $hh:$mm:$ss';
    }
    if (date.trim().isNotEmpty) {
      final dTrim = date.trim();
      if (dTrim.length == 10) {
        return '$dTrim 00:00:00';
      }
      final s = dTrim.replaceAll('T', ' ').split('.').first;
      if (RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$').hasMatch(s)) {
        return s;
      }
    }
    return '';
  }

  /// Whether this Lost & Found post was officially published by TAR UMT Admin.
  bool get isAdminPost {
    if (postedByAdmin == true) return true;
    final r = (userRole ?? '').toLowerCase().trim();
    if (r.contains('admin')) return true;
    final uid = (userId ?? '').toUpperCase().trim();
    if (uid.startsWith('A') || uid == 'ADMIN' || uid.contains('ADMIN')) return true;
    final aut = author.toLowerCase().trim();
    if (aut.contains('admin') || aut.contains('administrator')) return true;
    final con = contact.toLowerCase().trim();
    if (con.contains('admin@') || con.contains('administrator@')) return true;
    return false;
  }

  /// Admin posts are view-only and automatically hidden after 30 days.
  bool get isExpiredAdminPost {
    if (!isAdminPost) return false;
    final postDate = createdAt ?? DateTime.tryParse(date);
    if (postDate == null) return false;
    final now = DateTime.now();
    return now.difference(postDate).inDays >= 30;
  }

  /// Days remaining before an admin post expires (max 30 days)
  int get adminDaysRemaining {
    final postDate = createdAt ?? DateTime.tryParse(date);
    if (postDate == null) return 30;
    final diff = DateTime.now().difference(postDate).inDays;
    return (30 - diff).clamp(0, 30);
  }

  bool get isLost => type == LostItemType.lost;
  bool get isFound => type == LostItemType.found;
  bool get isPending => status == 'Pending';
  bool get isPotentialMatch => status == 'Potential Match' || status == 'Potential Owner Match';
  bool get isMatched => status == 'Matched';
  bool get isPendingClaim => status == 'Pending Claim';
  bool get isClosed {
    final s = status.toLowerCase().trim();
    return s == 'closed' || s == 'returned' || s == 'found' || s == 'claimed';
  }
  bool get isDisputed => status == 'Disputed';

  Color get statusBgColor {
    final s = status.toLowerCase().trim();
    if (s == 'pending' || s == 'open') {
      return const Color(0xFFFFF7ED); // Warm Amber 50
    } else if (s.contains('potential')) {
      return const Color(0xFFF3E8FF); // Purple 100
    } else if (s == 'matched') {
      return const Color(0xFFECFDF5); // Emerald 50
    } else if (s.contains('claim')) {
      return const Color(0xFFF0FDFA); // Teal 50
    } else if (s.contains('dispute')) {
      return const Color(0xFFFFF1F2); // Rose 50
    } else if (isClosed) {
      return const Color(0xFFEFF6FF); // Blue 50
    } else {
      return const Color(0xFFF8FAFC); // Slate 50
    }
  }

  Color get statusTextColor {
    final s = status.toLowerCase().trim();
    if (s == 'pending' || s == 'open') {
      return const Color(0xFFC2410C); // Warm Amber 700
    } else if (s.contains('potential')) {
      return const Color(0xFF7E22CE); // Purple 700
    } else if (s == 'matched') {
      return const Color(0xFF047857); // Emerald 700
    } else if (s.contains('claim')) {
      return const Color(0xFF0F766E); // Teal 700
    } else if (s.contains('dispute')) {
      return const Color(0xFFBE123C); // Rose 700
    } else if (isClosed) {
      return const Color(0xFF1D4ED8); // Blue 700
    } else {
      return const Color(0xFF334155); // Slate 700
    }
  }

  Color get statusBorderColor {
    final s = status.toLowerCase().trim();
    if (s == 'pending' || s == 'open') {
      return const Color(0xFFFDBA74); // Warm Amber 300
    } else if (s.contains('potential')) {
      return const Color(0xFFD8B4FE); // Purple 300
    } else if (s == 'matched') {
      return const Color(0xFF6EE7B7); // Emerald 300
    } else if (s.contains('claim')) {
      return const Color(0xFF5EEAD4); // Teal 300
    } else if (s.contains('dispute')) {
      return const Color(0xFFFDA4AF); // Rose 300
    } else if (isClosed) {
      return const Color(0xFF93C5FD); // Blue 300
    } else {
      return const Color(0xFFCBD5E1); // Slate 300
    }
  }
}

/// Represents an AI visual similarity match returned by the ResNet50 endpoint
class AiMatchResult {
  final String itemId;
  final String title;
  final String category;
  final String location;
  final String dateReported;
  final String? imageUrl;
  final double similarityScore;
  final String similarityPercentage;
  final double percentageNum;
  final String matchVerdict; // "High Match", "Potential Match", "Moderate Match"
  final int rank;
  final Map<String, dynamic> rawItem;

  AiMatchResult({
    required this.itemId,
    required this.title,
    required this.category,
    required this.location,
    required this.dateReported,
    this.imageUrl,
    required this.similarityScore,
    required this.similarityPercentage,
    required this.percentageNum,
    required this.matchVerdict,
    required this.rank,
    required this.rawItem,
  });

  factory AiMatchResult.fromJson(Map<String, dynamic> json) {
    final itemData = json['item'] as Map<String, dynamic>? ?? {};
    final score = (json['similarity_score'] as num?)?.toDouble() ?? 0.0;
    final pctNum = (json['percentage_num'] as num?)?.toDouble() ?? (score * 100);
    final verdict = json['match_verdict']?.toString() ??
        (pctNum >= 80 ? 'High Match' : (pctNum >= 65 ? 'Potential Match' : 'Moderate Match'));

    String? imgUrl = json['image_url']?.toString() ?? itemData['image_url']?.toString();
    if (imgUrl == null || imgUrl.isEmpty) {
      final imgs = itemData['images'] as List<dynamic>?;
      if (imgs != null && imgs.isNotEmpty) {
        final first = imgs.first;
        if (first is Map) {
          imgUrl = first['image_url']?.toString();
        } else {
          imgUrl = first?.toString();
        }
      }
    }

    final rawDateStr = itemData['created_at']?.toString() ?? itemData['date_reported']?.toString() ?? '';
    String formattedDateReported = rawDateStr;
    if (rawDateStr.isNotEmpty) {
      final clean = rawDateStr.replaceAll('T', ' ').split('.').first;
      if (RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$').hasMatch(clean)) {
        formattedDateReported = clean;
      } else if (clean.length == 10) {
        formattedDateReported = '$clean 00:00:00';
      }
    }

    return AiMatchResult(
      itemId: json['item_id']?.toString() ?? itemData['id']?.toString() ?? itemData['item_id']?.toString() ?? '',
      title: itemData['title']?.toString() ?? 'Unknown Item',
      category: itemData['category']?.toString() ?? 'Others',
      location: itemData['location']?.toString() ?? 'Campus Area',
      dateReported: formattedDateReported,
      imageUrl: imgUrl,
      similarityScore: score,
      similarityPercentage: json['similarity_percentage']?.toString() ?? '${pctNum.toStringAsFixed(1)}%',
      percentageNum: pctNum,
      matchVerdict: verdict,
      rank: (json['rank'] as num?)?.toInt() ?? 1,
      rawItem: itemData,
    );
  }

  Color get badgeColor {
    if (percentageNum >= 80) return const Color(0xFF16A34A); // Green: High Match
    if (percentageNum >= 65) return const Color(0xFF2563EB); // Blue: Potential Match
    return const Color(0xFFD97706); // Amber: Moderate Match
  }

  Color get badgeBgColor {
    if (percentageNum >= 80) return const Color(0xFFDCFCE7);
    if (percentageNum >= 65) return const Color(0xFFDBEAFE);
    return const Color(0xFFFEF3C7);
  }

  LostItem toLostItem(LostItemType oppositeType) {
    final rawCreated = rawItem['created_at']?.toString() ?? dateReported;
    return LostItem(
      id: itemId,
      type: oppositeType,
      title: title,
      category: category,
      location: location,
      date: dateReported,
      userId: rawItem['user_id']?.toString(),
      contact: rawItem['user_id']?.toString() ?? '',
      author: rawItem['user_name']?.toString() ?? rawItem['reporter_name']?.toString() ?? 'Campus Member',
      description: rawItem['description']?.toString() ?? '',
      status: rawItem['status']?.toString() ?? 'Pending',
      images: imageUrl != null && imageUrl!.isNotEmpty ? [imageUrl!] : null,
      createdAtStr: rawCreated,
      createdAt: DateTime.tryParse(rawCreated.replaceAll(' ', 'T')),
    );
  }
}

/// Represents an individual chat message in the ephemeral Firestore room for a match
class LostFoundChatMessage {
  final String id;
  final String matchId;
  final String senderId;
  final String senderName;
  final String text;
  final String type; // 'text', 'system', 'image'
  final String? imageUrl;
  final DateTime createdAt;

  LostFoundChatMessage({
    required this.id,
    required this.matchId,
    required this.senderId,
    required this.senderName,
    required this.text,
    this.type = 'text',
    this.imageUrl,
    required this.createdAt,
  });

  factory LostFoundChatMessage.fromFirestore(Map<String, dynamic> json, String docId) {
    DateTime ts = DateTime.now();
    final rawDate = json['created_at'] ?? json['timestamp'] ?? json['date'] ?? json['time'];
    if (rawDate != null) {
      if (rawDate is String) {
        ts = DateTime.tryParse(rawDate) ?? DateTime.now();
      } else {
        try {
          ts = (rawDate as dynamic).toDate();
        } catch (_) {
          try {
            ts = DateTime.parse(rawDate.toString());
          } catch (_) {
            ts = DateTime.now();
          }
        }
      }
    }

    final resolvedId = docId.isNotEmpty
        ? docId
        : (json['id']?.toString() ?? 'msg_${ts.millisecondsSinceEpoch}');

    return LostFoundChatMessage(
      id: resolvedId,
      matchId: json['match_id']?.toString() ?? json['matchId']?.toString() ?? '',
      senderId: json['sender_id']?.toString() ?? json['senderId']?.toString() ?? '',
      senderName: json['sender_name']?.toString() ?? json['senderName']?.toString() ?? 'Student',
      text: json['text']?.toString() ?? json['message']?.toString() ?? '',
      type: json['type']?.toString() ?? 'text',
      imageUrl: json['image_url']?.toString(),
      createdAt: ts,
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'match_id': matchId,
      'sender_id': senderId,
      'sender_name': senderName,
      'text': text,
      'type': type,
      'image_url': imageUrl,
      'created_at': createdAt.toIso8601String(),
    };
  }
}

/// Represents the match state stored in RDS `item_match_results` & Firestore `lost_found_matches`
class LostFoundMatch {
  final String matchId;
  final String lostItemId;
  final String foundItemId;
  final double similarityScore;
  final String matchStatus; // 'Potential Match', 'Matched', 'Pending Claim', 'Closed', 'Unmatched', 'Disputed'
  final String? proofImage;
  final String? createdAt;
  final String? updatedAt;
  final String? lostTitle;
  final String? foundTitle;
  final String? lostUserId;
  final String? foundUserId;
  final String? lostAuthor;
  final String? foundAuthor;

  LostFoundMatch({
    required this.matchId,
    required this.lostItemId,
    required this.foundItemId,
    required this.similarityScore,
    required this.matchStatus,
    this.proofImage,
    this.createdAt,
    this.updatedAt,
    this.lostTitle,
    this.foundTitle,
    this.lostUserId,
    this.foundUserId,
    this.lostAuthor,
    this.foundAuthor,
  });

  factory LostFoundMatch.fromJson(Map<String, dynamic> json) {
    return LostFoundMatch(
      matchId: json['match_id']?.toString() ?? '',
      lostItemId: json['lost_item_id']?.toString() ?? '',
      foundItemId: json['found_item_id']?.toString() ?? '',
      similarityScore: (json['similarity_score'] != null)
          ? double.tryParse(json['similarity_score'].toString()) ?? 0.85
          : 0.85,
      matchStatus: json['match_status']?.toString() ?? 'Potential Match',
      proofImage: json['proof_image']?.toString(),
      createdAt: json['created_at']?.toString(),
      updatedAt: json['updated_at']?.toString(),
      lostTitle: json['lost_title']?.toString(),
      foundTitle: json['found_title']?.toString(),
      lostUserId: json['lost_user_id']?.toString(),
      foundUserId: json['found_user_id']?.toString(),
      lostAuthor: json['lost_author']?.toString(),
      foundAuthor: json['found_author']?.toString(),
    );
  }
}
