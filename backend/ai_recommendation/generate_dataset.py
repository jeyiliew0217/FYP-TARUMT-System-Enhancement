"""
TAR UMT Forum - AI Recommendation Dataset Generator
Generates synthetic yet statistically grounded student interaction logs
to train the Personalized Recommendation Ranking Model.
"""

import os
import random
import numpy as np
import pandas as pd

CATEGORIES = [
    'Announcements',
    'Academic',
    'Assignments & Coursework',
    'Final Year Project (FYP)',
    'Study Groups',
    'General & Campus Life'
]

def generate_interaction_dataset(num_samples: int = 2500, output_path: str = None):
    np.random.seed(42)
    random.seed(42)

    rows = []
    user_ids = [f"240{random.randint(1000, 9999)}" for _ in range(120)]

    # Assign each synthetic user a primary interest and secondary interest
    user_profiles = {}
    for u in user_ids:
        primary = random.choice(CATEGORIES)
        secondary = random.choice([c for c in CATEGORIES if c != primary])
        user_profiles[u] = {'primary': primary, 'secondary': secondary}

    for i in range(num_samples):
        user_id = random.choice(user_ids)
        profile = user_profiles[user_id]
        category = random.choice(CATEGORIES)

        # Category Affinity Calculation
        if category == profile['primary']:
            category_affinity = np.clip(np.random.normal(0.78, 0.12), 0.35, 1.0)
            user_dwell_sec = np.random.exponential(scale=35.0) + 10.0
        elif category == profile['secondary']:
            category_affinity = np.clip(np.random.normal(0.50, 0.15), 0.15, 0.85)
            user_dwell_sec = np.random.exponential(scale=20.0) + 5.0
        else:
            category_affinity = np.clip(np.random.normal(0.12, 0.08), 0.0, 0.40)
            user_dwell_sec = np.random.exponential(scale=8.0)

        # Content Similarity (correlates with category affinity + noise)
        content_similarity = np.clip(
            category_affinity * 0.75 + np.random.normal(0.1, 0.15), 0.0, 1.0
        )

        # Post age in hours (from 0.5 to 168 hours = 1 week)
        age_hours = np.random.exponential(scale=36.0) + 0.5

        # Likes, replies, views
        likes = int(np.random.negative_binomial(1.5, 0.2))
        replies = int(np.random.negative_binomial(1.2, 0.25))
        views = int(likes * 5 + replies * 4 + np.random.exponential(scale=15.0))

        # Popularity score: log2(1 + 2*likes + 3*replies + 0.1*views)
        raw_pop = 2.0 * likes + 3.0 * replies + 0.1 * views
        popularity_score = float(np.log2(1.0 + raw_pop))

        # Has user already viewed this in session?
        seen_in_session = 1 if random.random() < 0.25 else 0

        # Freshness decay factor: exp(-0.015 * age_hours)
        freshness_score = float(np.exp(-0.0144 * age_hours))

        # True engagement probability function (Ground truth logic)
        # Latent score combining features:
        z = (
            3.2 * category_affinity +
            2.4 * content_similarity +
            0.85 * popularity_score +
            1.8 * freshness_score -
            2.2 * seen_in_session -
            3.1
        )
        # Sigmoid probability
        prob = 1.0 / (1.0 + np.exp(-z))
        engaged = 1 if random.random() < prob else 0

        rows.append({
            'user_id': user_id,
            'category': category,
            'category_affinity': round(float(category_affinity), 4),
            'content_similarity': round(float(content_similarity), 4),
            'popularity_score': round(float(popularity_score), 4),
            'age_hours': round(float(age_hours), 2),
            'freshness_score': round(float(freshness_score), 4),
            'seen_in_session': int(seen_in_session),
            'user_dwell_history_sec': round(float(user_dwell_sec), 1),
            'likes': int(likes),
            'replies': int(replies),
            'views': int(views),
            'engaged': int(engaged)
        })

    df = pd.DataFrame(rows)
    if output_path:
        os.makedirs(os.path.dirname(output_path), exist_ok=True)
        df.to_csv(output_path, index=False)
        print(f"Generated {len(df)} samples saved to: {output_path}")
        print(f"Engagement positive rate: {df['engaged'].mean() * 100:.2f}%")

    return df

if __name__ == '__main__':
    base_dir = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(base_dir, 'dataset', 'interaction_training_data.csv')
    generate_interaction_dataset(2500, out)

