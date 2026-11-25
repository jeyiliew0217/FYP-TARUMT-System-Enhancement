"""
TAR UMT Student Portal - AI Forum Content Moderation Model Training Pipeline
Trains a Machine Learning text classification model to detect:
0: Safe (Clean)
1: Profanity & Harassment
2: Academic Dishonesty (Exam leaks, assignment buying)
3: Sensitive Personal Information (PII, MyKad IC, passwords)
4: Scams & Illegal Activities
"""

import os
import joblib
import pandas as pd
import numpy as np
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.naive_bayes import MultinomialNB
from sklearn.ensemble import VotingClassifier
from sklearn.model_selection import train_test_split, cross_val_score
from sklearn.metrics import classification_report, accuracy_score, confusion_matrix

CATEGORY_MAP = {
    0: 'Safe',
    1: 'Profanity & Harassment',
    2: 'Academic Dishonesty',
    3: 'Sensitive Personal Information',
    4: 'Scams & Illegal Activities'
}

def train_and_export_model():
    base_dir = os.path.dirname(os.path.abspath(__file__))
    dataset_path = os.path.join(base_dir, 'dataset', 'moderation_train_data.csv')
    model_output_path = os.path.join(base_dir, 'moderation_model.joblib')

    print("=" * 65)
    print("  TAR UMT FORUM AI CONTENT MODERATION - MODEL TRAINING")
    print("=" * 65)

    if not os.path.exists(dataset_path):
        raise FileNotFoundError(f"Training dataset not found at {dataset_path}")

    # 1. Load dataset
    df = pd.read_csv(dataset_path)
    print(f"Loaded {len(df)} samples from dataset.")
    print("\nClass distribution:")
    for label, count in df['label'].value_counts().sort_index().items():
        print(f"  Class {label} ({CATEGORY_MAP.get(label, 'Unknown')}): {count} samples")

    X = df['text'].astype(str).tolist()
    y = df['label'].astype(int).tolist()

    # 2. Vectorization: Sublinear TF-IDF with Unigrams, Bigrams & Trigrams
    vectorizer = TfidfVectorizer(
        ngram_range=(1, 3),
        max_features=10000,
        sublinear_tf=True,
        lowercase=True,
        token_pattern=r'(?u)\b[\w\*\-]{2,}\b'
    )
    X_tfidf = vectorizer.fit_transform(X)

    # 3. Train-Test Split for validation
    X_train, X_test, y_train, y_test = train_test_split(
        X_tfidf, y, test_size=0.2, random_state=42, stratify=y
    )

    # 4. Ensemble Classifier: Logistic Regression + Multinomial Naive Bayes
    clf_lr = LogisticRegression(C=5.0, max_iter=1000, random_state=42)
    clf_nb = MultinomialNB(alpha=0.1)

    ensemble = VotingClassifier(
        estimators=[('lr', clf_lr), ('nb', clf_nb)],
        voting='soft'
    )
    ensemble.fit(X_train, y_train)

    # 5. Evaluate on test set
    y_pred = ensemble.predict(X_test)
    test_acc = accuracy_score(y_test, y_pred)

    print("\n" + "-" * 65)
    print(f"Test Accuracy: {test_acc * 100:.2f}%")
    print("-" * 65)
    print("\nClassification Report:\n")
    unique_labels = sorted(list(set(y_test) | set(y_pred)))
    target_names = [CATEGORY_MAP.get(lbl, str(lbl)) for lbl in unique_labels]
    print(classification_report(y_test, y_pred, labels=unique_labels, target_names=target_names, zero_division=0))

    # 6. Cross-Validation Score across entire dataset
    cv_scores = cross_val_score(ensemble, X_tfidf, y, cv=5)
    print(f"5-Fold Cross Validation Accuracy: {cv_scores.mean() * 100:.2f}% (+/- {cv_scores.std() * 100:.2f}%)")

    # 7. Retrain on complete dataset for maximum production accuracy
    final_vectorizer = TfidfVectorizer(
        ngram_range=(1, 3),
        max_features=12000,
        sublinear_tf=True,
        lowercase=True,
        token_pattern=r'(?u)\b[\w\*\-]{2,}\b'
    )
    X_full = final_vectorizer.fit_transform(X)

    final_model = VotingClassifier(
        estimators=[
            ('lr', LogisticRegression(C=5.0, max_iter=1000, random_state=42)),
            ('nb', MultinomialNB(alpha=0.1))
        ],
        voting='soft'
    )
    final_model.fit(X_full, y)

    # 8. Export trained bundle
    model_payload = {
        'model': final_model,
        'vectorizer': final_vectorizer,
        'category_map': CATEGORY_MAP,
        'version': '1.0.0-tarumt-fyp',
        'metrics': {
            'test_accuracy': float(test_acc),
            'cv_mean': float(cv_scores.mean()),
            'sample_count': len(df)
        }
    }

    joblib.dump(model_payload, model_output_path)
    print(f"\nModel exported successfully to: {model_output_path}")
    print("=" * 65)

if __name__ == '__main__':
    train_and_export_model()

