"""
TAR UMT Forum - AI Personalized Recommendation Model Training Pipeline
Trains a ranking machine learning model predicting user engagement
and extracts optimal weighting parameters for the client-side recommendation engine.
"""

import os
import joblib
import numpy as np
import pandas as pd
from sklearn.model_selection import train_test_split, cross_val_score
from sklearn.linear_model import LogisticRegression
from sklearn.ensemble import GradientBoostingClassifier
from sklearn.metrics import roc_auc_score, accuracy_score, classification_report
from sklearn.feature_extraction.text import TfidfVectorizer

FEATURE_COLS = [
    'category_affinity',
    'content_similarity',
    'popularity_score',
    'freshness_score',
    'seen_in_session'
]

CAMPUS_FORUM_CORPUS = [
    "Final Year Project FYP supervisor selection and research proposal submission",
    "Academic timetable schedule add drop course subject practical lecture",
    "Assignment coursework rubrics group discussion programming java flutter python",
    "Study group for database systems software architecture mathematics calculus",
    "General campus life lost and found canteen food parking hostel accommodation",
    "Campus announcements convocation holiday exam timetable release notice",
    "Cloud computing practical docker kubernetes backend deployment apache mysql",
    "Mobile app development flutter dart state management android studio project",
    "RSD FYP software engineering project presentation milestone submission",
    "Midterm revision tips past year exam questions tutorial solutions"
]

def train_recommender_model():
    base_dir = os.path.dirname(os.path.abspath(__file__))
    dataset_path = os.path.join(base_dir, 'dataset', 'interaction_training_data.csv')
    model_output_path = os.path.join(base_dir, 'recommender_model.joblib')

    print("=" * 65)
    print("  TAR UMT FORUM AI RECOMMENDATION MODEL TRAINING")
    print("=" * 65)

    if not os.path.exists(dataset_path):
        raise FileNotFoundError(f"Dataset not found at {dataset_path}")

    df = pd.read_csv(dataset_path)
    print(f"Loaded {len(df)} interaction logs.")

    X = df[FEATURE_COLS].values
    y = df['engaged'].values

    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.20, random_state=42, stratify=y
    )

    # 1. Train Logistic Regression Ranker (interpretable feature weights)
    lr_model = LogisticRegression(max_iter=1000, C=1.5, random_state=42)
    lr_model.fit(X_train, y_train)

    # 2. Train Gradient Boosting Classifier for non-linear interactions
    gb_model = GradientBoostingClassifier(
        n_estimators=100, learning_rate=0.08, max_depth=3, random_state=42
    )
    gb_model.fit(X_train, y_train)

    # Evaluation
    lr_preds = lr_model.predict(X_test)
    lr_probs = lr_model.predict_proba(X_test)[:, 1]
    gb_preds = gb_model.predict(X_test)
    gb_probs = gb_model.predict_proba(X_test)[:, 1]

    print("\n--- Model Evaluation ---")
    print(f"Logistic Regression AUC: {roc_auc_score(y_test, lr_probs):.4f} | Accuracy: {accuracy_score(y_test, lr_preds) * 100:.2f}%")
    print(f"Gradient Boosting   AUC: {roc_auc_score(y_test, gb_probs):.4f} | Accuracy: {accuracy_score(y_test, gb_preds) * 100:.2f}%")

    cv_scores = cross_val_score(lr_model, X, y, cv=5, scoring='roc_auc')
    print(f"5-Fold CV ROC-AUC: {cv_scores.mean():.4f} (+/- {cv_scores.std():.4f})")

    # Extract learned feature weights
    raw_weights = lr_model.coef_[0]
    weight_dict = {col: float(w) for col, w in zip(FEATURE_COLS, raw_weights)}
    print("\nLearned Model Weights:")
    for k, v in weight_dict.items():
        print(f"  {k:<22}: {v:+.4f}")

    # Normalize positive scoring weights for client-side engine (alpha, beta, gamma, delta)
    pos_weights = {
        'alpha_category': max(0.1, weight_dict.get('category_affinity', 1.0)),
        'beta_content': max(0.1, weight_dict.get('content_similarity', 0.8)),
        'gamma_popularity': max(0.05, weight_dict.get('popularity_score', 0.5)),
        'delta_freshness': max(0.05, weight_dict.get('freshness_score', 0.6)),
    }
    total_pos = sum(pos_weights.values())
    norm_weights = {k: round(v / total_pos, 4) for k, v in pos_weights.items()}
    norm_weights['seen_penalty'] = round(abs(weight_dict.get('seen_in_session', 0.35)), 4)
    norm_weights['decay_lambda'] = 0.0144 # 48 hours half-life

    print("\nNormalized Engine Hyperparameters:")
    for k, v in norm_weights.items():
        print(f"  {k:<20}: {v}")

    # 3. Train Content Vectorizer for semantic text similarity
    content_vectorizer = TfidfVectorizer(
        ngram_range=(1, 2),
        max_features=2500,
        sublinear_tf=True,
        lowercase=True,
        stop_words='english'
    )
    content_vectorizer.fit(CAMPUS_FORUM_CORPUS)

    # 4. Save model bundle
    bundle = {
        'model': lr_model,
        'gb_model': gb_model,
        'feature_names': FEATURE_COLS,
        'weights': norm_weights,
        'intercept': float(lr_model.intercept_[0]),
        'content_vectorizer': content_vectorizer,
        'version': '1.0.0'
    }

    joblib.dump(bundle, model_output_path)
    print(f"\nRecommendation model successfully saved to: {model_output_path}")
    print("=" * 65)

    return bundle

if __name__ == '__main__':
    train_recommender_model()

