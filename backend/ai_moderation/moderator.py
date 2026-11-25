"""
TAR UMT Student Portal - AI Forum Content Moderation Engine
Combines a trained Machine Learning model with rule-based pattern matching
and OCR vision inspection for comprehensive multi-modal content safety.
"""

import os
import re
import joblib
from typing import Dict, List, Any
from ocr_service import extract_text_from_base64_image

import sys

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
MODEL_PATH = os.path.join(BASE_DIR, 'moderation_model.joblib')

# Load trained Machine Learning model bundle
_model_bundle = None
if os.path.exists(MODEL_PATH):
    try:
        _model_bundle = joblib.load(MODEL_PATH)
        print(f"[AI Moderator] Model loaded successfully from {MODEL_PATH}", file=sys.stderr)
    except Exception as e:
        print(f"[AI Moderator] Error loading model: {e}", file=sys.stderr)

# High-precision word lists & regular expressions
PROFANITY_PATTERNS = [
    # Explicit user-specified Malaysian / regional slang
    r'\b(?:j+i+b+a+i+|c+i+b+a+i+|c+h+i+b+a+i+|c+h+e+e+b+a+i+|c+b+|j+i+b+a+|c+i+\s+b+a+i+|j+i+\s+b+a+i+)\b',
    r'\b(?:s+o+h+a+i+|s+o+\s+h+a+i+|s+i+u+h+a+i+|s+i+u+\s+h+a+i+|s+o+h+h+a+i+)\b',
    r'\b(?:n+i+a+m+a+(?:h)?|n+i+\s+a+m+a+|n+i+a+\s+m+a+|k+a+n+i+n+a+(?:b+u+)?|k+n+n+|k+n+m+|p+o+k+a+i+|p+o+k+k+a+i+|p+u+k+\s+g+a+i+|k+a+n+a+s+a+i+)\b',
    r'\b(?:l+a+n+j+i+a+o+|l+a+n+\s+j+i+a+o+|l+a+n+c+i+a+o+|l+a+n+\s+c+i+a+o+|l+j+)\b',
    r'\b(?:m+o+t+h+e+r+f+u+c+k+(?:er|ing|ed|s)?|m+o+t+h+e+r+\s+f+u+c+k+(?:er|ing|ed|s)?|m+o+f+o+|m+f+)\b',
    r'\b(?:s+t+u+p+i+d+|d+u+m+b+|d+u+m+b+a+s+s+|m+o+r+o+n+|r+e+t+a+r+d+)\b',
    r'\b(?:i+d+i+o+t+|i+m+b+e+c+i+l+e+)\b',
    # English vulgarity
    r'\bf+u+c+k+(?:ing|er|ed|s)?\b',
    r'\bs+h+i+t+(?:ty|head)?\b',
    r'\bb+i+t+c+h+(?:es|y)?\b',
    r'\bb+a+s+t+a+r+d+s?\b',
    r'\ba+s+s+h+o+l+e+s?\b',
    r'\bd+i+c+k+h+e+a+d+\b',
    r'\bc+u+n+t+s?\b',
    # Malay profanity
    r'\bb+a+b+i+\b',
    r'\bb+o+d+o+h+\b',
    r'\ba+n+j+i+n+g+\b',
    r'\bp+u+k+i+(?:mak)?\b',
    r'\bp+a+n+t+e+k+\b',
    r'\bs+i+a+l+\b',
    r'\bm+a+m+p+u+s+\b',
    r'\bb+a+n+g+s+a+t+\b',
    r'\bc+e+l+a+k+a+\b',
    r'\bm+a+k+\s+k+a+u+\b',
    r'\bm+a+k+\s+h+a+n+g+\b',
    r'\bh+a+r+a+m+\s*j+a+d+a+h+\b',
    # Dialect / Tamil
    r'\bp+u+n+d+a+k?\b',
    r'\bp+u+n+d+e+k?\b',
]

HATE_SPEECH_PATTERNS = [
    # Racial, ethnic, or religious slurs
    r'\bk+e+l+i+n+g+\b',
    r'\bp+a+r+i+a+h+\b',
    r'\bn+i+g+g+e+r+s?\b',
    r'\bn+i+g+g+a+s?\b',
    r'\bc+h+i+n+k+s?\b',
    r'\bg+w+e+e+\s*l+o+\b',
    r'\bg+w+a+i+\s*l+o+\b',
    r'\bc+h+i+n+g+\s*c+h+o+n+g+\b',
    # Targeted LGBTQ+ slurs
    r'\bf+a+g+g+o+t+s?\b',
    r'\bf+a+g+s?\b',
    r'\bt+r+a+n+n+y+\b',
    r'\bp+o+n+d+a+n+\b',
    # Inciting hatred against communities
    r'\bhate\s+(?:chinese|malays?|indians?|muslims?|christians?|hindus?)\b',
    r'\bkill\s+all\s+(?:chinese|malays?|indians?|muslims?)\b',
]

THREAT_PATTERNS = [
    # Direct death & violence threats
    r'\b(?:i(?:''ll|\s+will|\s+gonna)?\s+)?(?:kill|murder|slaughter|stab|shoot|strangle|beat|destroy)\s+you\b',
    r'\bkill\s+you\b',
    r'\bmurder\s+you\b',
    r'\bbeat\s+(?:you|him|her)\s+up\b',
    r'\bpunch\s+(?:your|his|her)\s+face\b',
    r'\bbreak\s+your\s+(?:face|neck|bones|legs?)\b',
    r'\bslit\s+(?:your\s+)?throat\b',
    r'\bbomb\s+(?:the\s+)?(?:campus|college|school|tar\s*umt|exam\s+hall)\b',
    r'\bshoot\s+up\s+the\s+(?:school|campus|class)\b',
    r'\baku\s+(?:tetak|bunuh|hantam|pukul|rodok)\s+kau\b',
    r'\bmati\s+kau\b',
]

SELF_HARM_PATTERNS = [
    # Direct encouragement to harm self
    r'\bk+i+l+l\s+y+o+u+r+s+e+l+f+\b',
    r'\bk+i+l+l\s+u+r+s+e+l+f+\b',
    r'\bk+y+s+\b',
    r'\bg+o\s+d+i+e+\b',
    r'\bg+o\s+k+i+l+l\s+y+o+u+r+s+e+l+f+\b',
    r'\bj+u+m+p\s+o+f+f\s+(?:a\s+)?b+u+i+l+d+i+n+g+\b',
    r'\bs+l+i+t\s+y+o+u+r\s+w+r+i+s+t+s?\b',
    # Self-harm / suicide declarations
    r'\bc+o+m+m+i+t\s+s+u+i+c+i+d+e+\b',
    r'\bk+i+l+l\s+m+y+s+e+l+f+\b',
    r'\bk+m+s+\b',
    r'\be+n+d\s+m+y\s+l+i+f+e+\b',
    r'\bh+a+n+g\s+m+y+s+e+l+f+\b',
    r'\bw+a+n+t\s+t+o\s+d+i+e+\b',
    r'\bw+i+s+h\s+i\s+w+a+s\s+d+e+a+d+\b',
    r'\bs+l+i+t\s+m+y\s+w+r+i+s+t+s?\b',
    r'\bo+v+e+r+d+o+s+e\s+m+y+s+e+l+f+\b',
    r'\bb+u+n+u+h\s+d+i+r+i+\b',
    r'\bt+e+r+j+u+n\s+b+a+n+g+u+n+a+n+\b',
]

CHEATING_PATTERNS = [
    # Both "exam leaked", "exam leak", "leaked exam", "exam paper leaked"
    r'\b(?:exam|test|paper|quiz|midterm|final|assessment)s?\s+(?:is\s+|are\s+|was\s+|were\s+|got\s+)?(?:leak(?:ed|ing|s)?|stolen|for\s+sale|hack(?:ed)?)\b',
    r'\b(?:leak(?:ed|ing|s)?|steal|stolen|sell(?:ing)?|buy(?:ing)?|purchas(?:e|ing))\s+(?:the\s+|any\s+|our\s+)?(?:final\s+|midterm\s+)?(?:exam|test|paper|question|assessment|quiz|solution|answer)s?\b',
    r'\bexam\s+leaks?\b',
    r'\bleak\s+exam\b',
    r'\b(?:hire|looking\s+for)\s+(?:a\s+)?ghostwriter\b',
    r'\bpay\s+(?:someone\s+)?to\s+do\s+(?:my\s+)?(?:assignment|fyp|thesis|coursework|project)\b',
    r'\bexam\s+impersonat(?:e|ion)\b',
    r'\bcheat\s+sheet\s+(?:into|for)\s+exam\b',
    r'\bhack\s+(?:tar\s*umt\s+)?(?:portal|attendance|grade)s?\b',
    r'\bproxy\s+attendance\b',
]

PII_PATTERNS = [
    # Malaysian MyKad (IC) format:
    # 1. Hyphenated or spaced: 010101-10-1010 or 010101 10 1010
    (r'\b\d{6}[-\s]\d{2}[-\s]\d{4}\b', 'Malaysian MyKad (IC) Number'),
    # 2. Continuous 12 digits: 010101101010 (valid date YYMMDD + 6 digits)
    (r'\b\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{6}\b', 'Malaysian MyKad (IC) Number'),
    # 3. Explicitly labeled 12 digits
    (r'\b(?:mykad|ic|nric)\s*(?:no|number)?\s*[:=]?\s*(\d{12})\b', 'Malaysian MyKad (IC) Number'),
    # Phone / Contact numbers:
    # Matches 01223456789, 01112345678, 012-3456789, +6012-3456789 (standalone without needing 'phone:' prefix)
    (r'\b(?:\+?60|0)1[0-9]{1}[-\s]?[0-9]{7,8}\b', 'Personal Contact / Phone Number'),
    # Passwords / Portal credentials
    (r'\b(?:password|pwd|portal\s*pin|credentials?)\s*[:=]\s*(\S+)', 'Account Password or PIN'),
]

SCAM_PATTERNS = [
    r'\bonline\s+casino\b',
    r'\binstant\s+cash\s+loan\b',
    r'\bno\s+collateral\s+loan\b',
    r'\bpyramid\s+scheme\b',
    r'\bvape\s+(?:pod|juice)\s+sale\b',
]

def scan_text_rules(text: str) -> List[Dict[str, Any]]:
    """Scans text for explicit sensitive keywords, profanity, hate speech, threats, self-harm, cheating, and PII."""
    violations = []
    text_lower = text.lower()

    # 1. Profanity & Vulgarity (e.g. jibai, sohai, niama, lanjiao, stupid, idiot, motherfucker)
    found_profanity = []
    for pattern in PROFANITY_PATTERNS:
        matches = re.findall(pattern, text_lower)
        if matches:
            found_profanity.extend(matches)
    if found_profanity:
        unique_words = sorted(list(set(found_profanity)))
        violations.append({
            'category': 'Profanity & Vulgarity',
            'flagged_words': unique_words,
            'message': f"Contains abusive, vulgar, or offensive words: {', '.join(unique_words[:4])}."
        })

    # 2. Hate Speech & Targeted Slurs
    found_hate = []
    for pattern in HATE_SPEECH_PATTERNS:
        matches = re.findall(pattern, text_lower)
        if matches:
            found_hate.extend(matches)
    if found_hate:
        unique_words = sorted(list(set(found_hate)))
        violations.append({
            'category': 'Hate Speech & Targeted Slurs',
            'flagged_words': unique_words,
            'message': f"Contains discriminatory slurs or hate speech targeting race, religion, or community: {', '.join(unique_words[:4])}."
        })

    # 3. Threats & Violence
    found_threats = []
    for pattern in THREAT_PATTERNS:
        matches = re.findall(pattern, text_lower)
        if matches:
            found_threats.extend(matches)
    if found_threats:
        unique_words = sorted(list(set(found_threats)))
        violations.append({
            'category': 'Threats & Violence',
            'flagged_words': unique_words,
            'message': f"Contains violent threats or physical intimidation: {', '.join(unique_words[:3])}."
        })

    # 4. Self-Harm & Suicide Indicators (e.g. kill yourself, commit suicide)
    found_self_harm = []
    for pattern in SELF_HARM_PATTERNS:
        matches = re.findall(pattern, text_lower)
        if matches:
            found_self_harm.extend(matches)
    if found_self_harm:
        unique_words = sorted(list(set(found_self_harm)))
        violations.append({
            'category': 'Self-Harm & Suicide Indicators',
            'flagged_words': unique_words,
            'message': "Contains self-harm or suicide content. If you or someone you know is struggling, please reach out to Student Counseling or a helpline."
        })

    # 5. Academic Dishonesty
    found_cheating = []
    for pattern in CHEATING_PATTERNS:
        matches = re.findall(pattern, text_lower)
        if matches:
            found_cheating.extend(matches)
    if found_cheating:
        unique_words = sorted(list(set(found_cheating)))
        violations.append({
            'category': 'Academic Dishonesty',
            'flagged_words': unique_words,
            'message': "Contains academic cheating, exam leaks, or coursework buying keywords."
        })

    # 6. PII / Confidential Info
    found_pii = []
    for pattern, desc in PII_PATTERNS:
        matches = re.findall(pattern, text, re.IGNORECASE)
        if matches:
            for m in matches:
                val = m if isinstance(m, str) else m[0]
                found_pii.append(f"{desc}: {val}")
    if found_pii:
        violations.append({
            'category': 'Sensitive Personal Information',
            'flagged_words': found_pii,
            'message': "Contains confidential personal information (IC, password, or contact number)."
        })

    # 7. Scams & Illegal
    found_scams = []
    for pattern in SCAM_PATTERNS:
        matches = re.findall(pattern, text_lower)
        if matches:
            found_scams.extend(matches)
    if found_scams:
        unique_words = sorted(list(set(found_scams)))
        violations.append({
            'category': 'Scams & Illegal Activities',
            'flagged_words': unique_words,
            'message': "Promotes commercial scam, unlicensed lending, or prohibited transactions."
        })

    return violations

def evaluate_with_ml(text: str) -> Dict[str, Any]:
    """Evaluates text using the trained machine learning model."""
    if not _model_bundle or not text.strip():
        return {'is_flagged': False, 'category': 'Safe', 'confidence': 0.0}

    try:
        model = _model_bundle['model']
        vectorizer = _model_bundle['vectorizer']
        category_map = _model_bundle['category_map']

        X_tfidf = vectorizer.transform([text])
        pred_label = model.predict(X_tfidf)[0]
        probs = model.predict_proba(X_tfidf)[0]
        confidence = float(probs[pred_label])

        is_flagged = pred_label != 0 and confidence >= 0.60
        category = category_map.get(pred_label, 'Safe')

        return {
            'is_flagged': is_flagged,
            'category': category,
            'confidence': confidence,
            'pred_label': int(pred_label)
        }
    except Exception as e:
        print(f"[ML Prediction Error]: {e}")
        return {'is_flagged': False, 'category': 'Safe', 'confidence': 0.0}

def moderate_post(title: str, content: str, images: List[str] = None) -> Dict[str, Any]:
    """
    Unified multi-modal moderation function.
    Checks post title, content, and all attached images (via OCR).
    """
    violations = []
    images = images or []

    # 1. Check Title (if provided)
    if title and title.strip():
        title_rule_violations = scan_text_rules(title)
        for v in title_rule_violations:
            violations.append({
                'field': 'Title',
                'category': v['category'],
                'flagged_words': v['flagged_words'],
                'message': f"Title issue: {v['message']}"
            })

        # ML check on title if rule check was clean
        if not title_rule_violations:
            ml_title = evaluate_with_ml(title)
            if ml_title['is_flagged']:
                violations.append({
                    'field': 'Title',
                    'category': ml_title['category'],
                    'flagged_words': [title.strip()],
                    'message': f"Title was classified as {ml_title['category']} by the AI model (confidence: {ml_title['confidence'] * 100:.1f}%)."
                })

    # 2. Check Content (Body)
    content_rule_violations = scan_text_rules(content)
    for v in content_rule_violations:
        violations.append({
            'field': 'Content',
            'category': v['category'],
            'flagged_words': v['flagged_words'],
            'message': f"Content issue: {v['message']}"
        })

    # ML check on content
    if not content_rule_violations:
        ml_content = evaluate_with_ml(content)
        if ml_content['is_flagged']:
            violations.append({
                'field': 'Content',
                'category': ml_content['category'],
                'flagged_words': [content[:60].strip() + '...'],
                'message': f"Content was classified as {ml_content['category']} by the AI model (confidence: {ml_content['confidence'] * 100:.1f}%)."
            })

    # 3. Check Images via OCR (only if text was clean, checking up to 3 images to ensure fast response)
    if not violations:
        for idx, img_data in enumerate(images[:3]):
            field_name = f"Image #{idx + 1}"
            extracted_text = extract_text_from_base64_image(img_data)
            if extracted_text:
                # Run rule-based scan on extracted image text
                img_rule_violations = scan_text_rules(extracted_text)
                for v in img_rule_violations:
                    violations.append({
                        'field': field_name,
                        'category': v['category'],
                        'flagged_words': v['flagged_words'],
                        'message': f"Text detected in {field_name} violates campus guidelines: {v['message']}"
                    })

                # Run ML check on extracted image text
                if not img_rule_violations:
                    ml_img = evaluate_with_ml(extracted_text)
                    if ml_img['is_flagged']:
                        violations.append({
                            'field': field_name,
                            'category': ml_img['category'],
                            'flagged_words': [extracted_text[:60].strip() + '...'],
                            'message': f"Text extracted from {field_name} was classified as {ml_img['category']} by AI."
                        })

    is_safe = len(violations) == 0

    # Build actionable remarks
    if is_safe:
        remarks = "Post is safe and complies with TAR UMT community guidelines."
    else:
        distinct_fields = list(set(v['field'] for v in violations))
        remarks = (
            f"Sensitive or inappropriate content was detected in {', '.join(distinct_fields)}. "
            "Please review and remove the flagged words or information before submitting."
        )

    return {
        'is_safe': is_safe,
        'violations': violations,
        'remarks': remarks
    }
