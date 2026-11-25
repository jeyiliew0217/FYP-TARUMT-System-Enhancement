"""
TAR UMT Forum AI Content Moderation - CLI Runner
Allows PHP backend (or any caller) to evaluate posts directly:
  python moderator_cli.py --input <path_to_json_file>
or via stdin.
"""

import sys
import json
import os

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, BASE_DIR)

from moderator import moderate_post

def main():
    try:
        if len(sys.argv) > 2 and sys.argv[1] == '--input':
            with open(sys.argv[2], 'r', encoding='utf-8') as f:
                data = json.load(f)
        else:
            data = json.load(sys.stdin)

        title = str(data.get('title', '')).strip()
        content = str(data.get('content', '')).strip()
        images = data.get('images', [])
        if not isinstance(images, list):
            images = []

        result = moderate_post(title=title, content=content, images=images)
        print(json.dumps(result))
    except Exception as e:
        print(json.dumps({
            'is_safe': False,
            'violations': [{
                'field': 'System',
                'category': 'Error',
                'flagged_words': [],
                'message': f"Moderation CLI error: {str(e)}"
            }],
            'remarks': 'Error executing AI moderation inspection.'
        }))

if __name__ == '__main__':
    main()

