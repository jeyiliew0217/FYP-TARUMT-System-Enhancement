"""
TAR UMT Forum - AI Recommendation Engine Service
Scores and ranks forum posts using trained ML parameters, category affinity,
semantic similarity, and freshness decay.
"""

import os
import joblib
import numpy as np
from typing import Dict, List, Any

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
MODEL_PATH = os.path.join(BASE_DIR, 'recommender_model.joblib')

_bundle = None
if os.path.exists(MODEL_PATH):
    try:
        _bundle = joblib.load(MODEL_PATH)
    except Exception as e:
        print(f"[AI Recommender] Error loading model: {e}")

DEFAULT_WEIGHTS = {
    'alpha_category': 0.406,
    'beta_content': 0.297,
    'gamma_popularity': 0.1088,
    'delta_freshness': 0.1882,
    'seen_penalty': 2.0837,
    'decay_lambda': 0.0144
}

def get_recommendation_parameters() -> Dict[str, Any]:
    """Returns the trained model weights and hyperparameters."""
    if _bundle and 'weights' in _bundle:
        weights = dict(_bundle['weights'])
    else:
        weights = dict(DEFAULT_WEIGHTS)

    return {
        'status': 'success',
        'version': _bundle.get('version', '1.0.0') if _bundle else '1.0.0-fallback',
        'weights': weights,
        'algorithm': 'hybrid_collaborative_content_freshness',
        'explanation_templates': {
            'category_match': "🎯 High match in {category}",
            'reading_history': "✨ Based on your reading history",
            'popular': "🔥 Trending discussion in {category}",
            'fresh': "⚡ Freshly posted on campus"
        }
    }

def rank_candidates(
    posts: List[Dict[str, Any]],
    user_category_affinities: Dict[str, float] = None,
    read_post_ids: List[str] = None
) -> List[Dict[str, Any]]:
    """
    Ranks post candidates using model parameters and returns ranked posts with recommendation metadata.
    """
    weights = get_recommendation_parameters()['weights']
    user_category_affinities = user_category_affinities or {}
    read_post_ids = set(read_post_ids or [])

    alpha = weights['alpha_category']
    beta = weights['beta_content']
    gamma = weights['gamma_popularity']
    delta = weights['delta_freshness']
    decay_lambda = weights['decay_lambda']

    scored_posts = []
    for post in posts:
        post_id = str(post.get('post_id') or post.get('id') or '')
        category = post.get('category', 'General')
        likes = int(post.get('likes') or 0)
        replies = int(post.get('replies') or post.get('comments_count') or 0)
        views = int(post.get('views') or 0)
        age_hours = float(post.get('age_hours') or 12.0)
        is_seen = 1 if post_id in read_post_ids else 0

        # 1. Category Affinity (0.0 to 1.0)
        cat_affinity = float(user_category_affinities.get(category, 0.15))

        # 2. Content similarity prior
        content_sim = cat_affinity * 0.85 + 0.1

        # 3. Popularity Score
        pop_score = float(np.log2(1.0 + 2.0 * likes + 3.0 * replies + 0.1 * views))

        # 4. Freshness Score
        fresh_score = float(np.exp(-decay_lambda * age_hours))

        # Final weighted score
        raw_score = (
            alpha * cat_affinity +
            beta * content_sim +
            gamma * (pop_score / 4.0) +
            delta * fresh_score
        )

        if is_seen:
            raw_score *= 0.65

        match_pct = int(np.clip(raw_score * 100, 20, 99))

        # Recommendation Reason Rationale
        if cat_affinity >= 0.5:
            reason = f"🎯 High match in {category}"
        elif pop_score >= 2.5:
            reason = f"🔥 Trending with {likes} likes & {replies} replies"
        elif fresh_score >= 0.8:
            reason = "⚡ Fresh discussion"
        else:
            reason = "✨ Recommended for you"

        enriched_post = dict(post)
        enriched_post['recommendation_score'] = round(raw_score, 4)
        enriched_post['match_percentage'] = match_pct
        enriched_post['recommendation_reason'] = reason

        scored_posts.append(enriched_post)

    # Sort descending by score
    scored_posts.sort(key=lambda p: p['recommendation_score'], reverse=True)
    return scored_posts

if __name__ == '__main__':
    import json
    params = get_recommendation_parameters()
    print("Recommendation Parameters:")
    print(json.dumps(params, indent=2))

