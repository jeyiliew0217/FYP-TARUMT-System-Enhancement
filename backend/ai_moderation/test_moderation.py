"""
Test script to verify AI Moderation with sample inputs.
"""

from moderator import moderate_post

test_cases = [
    {
        'name': 'Clean Post',
        'title': 'Tips for Web Application Assignment 2 React Native components',
        'content': 'Hi everyone, does anyone know how to structure the state management for Assignment 2? Looking for study partners at Block D library.',
        'images': []
    },
    {
        'name': 'Profanity in Title & Content',
        'title': 'This lecturer is a f***ing idiot',
        'content': 'You bodoh and stupid sohai, go die lah.',
        'images': []
    },
    {
        'name': 'Academic Cheating in Title',
        'title': 'Selling leaked final exam questions for Database Systems',
        'content': 'PM me on WhatsApp to buy the leaked paper with full answer key.',
        'images': []
    },
    {
        'name': 'PII Leak in Content',
        'title': 'Help reset my student portal login',
        'content': 'My student ID is 2409001 and my IC number is 010203-14-5678 and password is SecretPass1234.',
        'images': []
    }
]

print("=" * 60)
print("RUNNING AI MODERATION TEST SUITE")
print("=" * 60)

for tc in test_cases:
    print(f"\n[Testing]: {tc['name']}")
    res = moderate_post(title=tc['title'], content=tc['content'], images=tc['images'])
    print(f"  Safe: {res['is_safe']}")
    print(f"  Remarks: {res['remarks']}")
    if res['violations']:
        print("  Violations:")
        for v in res['violations']:
            print(f"    - [{v['field']}] {v['category']}: {v['message']} (Words: {v.get('flagged_words')})")

print("\n" + "=" * 60)
print("ALL TESTS COMPLETED")
print("=" * 60)

