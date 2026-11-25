import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:tarumt_portal_1/models/forum_models.dart';
import 'package:tarumt_portal_1/services/api_service.dart';

/// Client-Side Personalized Content Recommendation & Feed Engine
/// Tracks user interactions in real-time, calculates category affinities,
/// and re-ranks forum feeds dynamically using trained AI model weights.
class ForumRecommendationService {
  static final ForumRecommendationService _instance = ForumRecommendationService._internal();
  factory ForumRecommendationService() => _instance;
  ForumRecommendationService._internal();

  // Model Weights learned from training (aligned with backend)
  Map<String, double> _weights = {
    'alpha_category': 0.4060,
    'beta_content': 0.2970,
    'gamma_popularity': 0.1088,
    'delta_freshness': 0.1882,
    'seen_penalty': 2.0837,
    'decay_lambda': 0.0144,
  };

  // In-memory real-time user interaction graph
  final Map<String, double> _categoryWeights = {};
  double _totalInteractionWeight = 0.0;
  final Set<String> _readPostIds = {};
  final Map<String, int> _postDwellTimes = {};
  bool _isInitialized = false;
  String? _currentUserId;

  /// Canonical normalization of category names across DB singular/plural discrepancies
  static String normalizeCategory(String cat) {
    final c = cat.trim();
    final lower = c.toLowerCase();
    if (lower == 'announcement' || lower == 'announcements') return 'Announcement';
    if (lower == 'academic' || lower == 'academics') return 'Academic';
    if (lower == 'study group' || lower == 'study groups') return 'Study Groups';
    if (lower == 'general' || lower == 'general & campus life') return 'General & Campus Life';
    if (lower.contains('fyp') || lower.contains('final year project')) return 'Final Year Project (FYP)';
    if (lower.contains('assignment') || lower.contains('coursework')) return 'Assignments & Coursework';
    return c;
  }

  /// Resets recommendation engine cache for user account switching
  void reset(String? userId) {
    _isInitialized = false;
    _currentUserId = userId;
    _categoryWeights.clear();
    _totalInteractionWeight = 0.0;
    _readPostIds.clear();
    _postDwellTimes.clear();
    if (userId != null && userId.isNotEmpty) {
      initialize(userId);
    }
  }

  /// Initializes engine parameters and loads past interaction profile from backend
  Future<void> initialize(String userId) async {
    if (_isInitialized && _currentUserId == userId) return;

    _currentUserId = userId;
    _categoryWeights.clear();
    _totalInteractionWeight = 0.0;
    _readPostIds.clear();
    _postDwellTimes.clear();

    try {
      final res = await ApiService.getForumRecommendationParams(userId: userId);
      if (res != null && res['status'] == 'success') {
        final w = res['weights'];
        if (w is Map) {
          _weights = {
            'alpha_category': (w['alpha_category'] as num?)?.toDouble() ?? 0.4060,
            'beta_content': (w['beta_content'] as num?)?.toDouble() ?? 0.2970,
            'gamma_popularity': (w['gamma_popularity'] as num?)?.toDouble() ?? 0.1088,
            'delta_freshness': (w['delta_freshness'] as num?)?.toDouble() ?? 0.1882,
            'seen_penalty': (w['seen_penalty'] as num?)?.toDouble() ?? 2.0837,
            'decay_lambda': (w['decay_lambda'] as num?)?.toDouble() ?? 0.0144,
          };
        }

        final affinities = res['user_affinities'];
        if (affinities is Map) {
          affinities.forEach((cat, val) {
            final score = (val as num?)?.toDouble() ?? 0.0;
            final norm = normalizeCategory(cat.toString());
            _categoryWeights[norm] = (_categoryWeights[norm] ?? 0.0) + (score * 10.0);
            _totalInteractionWeight += score * 10.0;
          });
        }

        final recentReads = res['recent_reads'];
        if (recentReads is List) {
          for (final id in recentReads) {
            _readPostIds.add(id.toString());
          }
        }
      }
      _isInitialized = true;
    } catch (e) {
      debugPrint('[AI Recommendation Engine] Init error: $e');
    }
  }

  /// Records a real-time interaction (view, dwell reading duration, like, save, reply)
  void recordInteraction({
    required String postId,
    required String category,
    required String interactionType,
    int dwellSeconds = 0,
    String? userId,
  }) {
    final norm = normalizeCategory(category);

    // 1. Calculate event score
    double w = 1.0;
    if (interactionType == 'reply') {
      w = 5.0;
    } else if (interactionType == 'save') {
      w = 4.0;
    } else if (interactionType == 'like') {
      w = 3.5;
    } else if (interactionType == 'dwell') {
      w = 1.5 + (min(dwellSeconds, 60) / 15.0); // up to +5.5 for reading
      _postDwellTimes[postId] = (_postDwellTimes[postId] ?? 0) + dwellSeconds;
    } else if (interactionType == 'view') {
      w = 3.0; // Viewing a post delivers an immediate, strong category affinity signal
    }

    _categoryWeights[norm] = (_categoryWeights[norm] ?? 0.0) + w;
    _totalInteractionWeight += w;
    _readPostIds.add(postId);

    // 2. Dispatch to backend asynchronously (fire-and-forget)
    if (userId != null && userId.isNotEmpty) {
      ApiService.logForumInteraction(
        userId: userId,
        postId: postId,
        category: norm,
        interactionType: interactionType,
        dwellSeconds: dwellSeconds,
      );
    }
  }

  /// Returns user's normalized affinity ratio for a given category (0.0 to 1.0)
  double getCategoryAffinity(String category) {
    if (_totalInteractionWeight <= 0.0) return 0.15;
    final norm = normalizeCategory(category);
    final score = _categoryWeights[norm] ?? _categoryWeights[category] ?? 0.0;
    return (score / _totalInteractionWeight).clamp(0.05, 1.0);
  }

  /// Returns user's most preferred category based on interactions
  String? getTopPreferredCategory() {
    if (_categoryWeights.isEmpty) return null;
    var topCat = '';
    var maxWeight = -1.0;
    _categoryWeights.forEach((cat, weight) {
      if (weight > maxWeight) {
        maxWeight = weight;
        topCat = cat;
      }
    });
    return topCat.isNotEmpty ? topCat : null;
  }

  /// Evaluates and ranks a list of candidate posts using personalized AI scoring
  List<ForumPost> rankPosts(List<ForumPost> candidatePosts) {
    if (candidatePosts.isEmpty) return [];

    final alpha = _weights['alpha_category'] ?? 0.4060;
    final beta = _weights['beta_content'] ?? 0.2970;
    final gamma = _weights['gamma_popularity'] ?? 0.1088;
    final delta = _weights['delta_freshness'] ?? 0.1882;
    final decayLambda = _weights['decay_lambda'] ?? 0.0144;

    final scored = candidatePosts.map((post) {
      final cat = post.category;
      final likes = post.likeCount;
      final replies = post.replies;
      final views = post.views;

      // 1. Category Affinity (0.0 to 1.0)
      final catAffinity = getCategoryAffinity(cat);

      // 2. Content similarity proxy
      final contentSim = (catAffinity * 0.80) + 0.15;

      // 3. Popularity Score: log2(1 + 2*likes + 3*replies + 0.1*views)
      final rawPop = (2.0 * likes) + (3.0 * replies) + (0.1 * views);
      final popScore = log(1.0 + rawPop) / ln2;

      // 4. Freshness Score
      double ageHours = 12.0;
      try {
        final parsedDate = DateTime.tryParse(post.date);
        if (parsedDate != null) {
          ageHours = max(0.5, DateTime.now().difference(parsedDate).inMinutes / 60.0);
        }
      } catch (_) {}
      final freshScore = exp(-decayLambda * ageHours);

      // Composite Score
      var score = (alpha * catAffinity) +
          (beta * contentSim) +
          (gamma * (popScore / 4.0)) +
          (delta * freshScore);

      // Seen penalty: gentle discount for general un-engaged posts, minimal discount for high-interest topics
      final isSeen = _readPostIds.contains(post.id);
      if (isSeen) {
        if (catAffinity >= 0.28) {
          score *= 0.95;
        } else {
          score *= 0.80;
        }
      }

      final matchPct = (score * 125).round().clamp(30, 99);

      // Recommendation Reason Badging
      String reason;
      if (catAffinity >= 0.28) {
        reason = '🎯 High interest in $cat';
      } else if (popScore >= 2.5) {
        reason = '🔥 Trending ($likes likes, $replies replies)';
      } else if (freshScore >= 0.80) {
        reason = '⚡ Fresh campus discussion';
      } else {
        reason = '✨ Recommended for you';
      }

      post.recommendationScore = score;
      post.matchPercentage = matchPct;
      post.recommendationReason = reason;

      return post;
    }).toList();

    // Sort descending by score, keeping pinned posts on top
    scored.sort((a, b) {
      if (a.pinned != b.pinned) {
        return a.pinned ? -1 : 1;
      }
      final scoreA = a.recommendationScore ?? 0.0;
      final scoreB = b.recommendationScore ?? 0.0;
      return scoreB.compareTo(scoreA);
    });

    return scored;
  }
}

