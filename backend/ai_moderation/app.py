"""
TAR UMT Forum AI Content Moderation Microservice
Hosts REST API on port 5005 for real-time post title, content, and image verification.
"""

from flask import Flask, request, jsonify
from flask_cors import CORS
from moderator import moderate_post, _model_bundle
import os

app = Flask(__name__)
CORS(app)

@app.route('/health', methods=['GET'])
def health_check():
    return jsonify({
        'status': 'healthy',
        'service': 'TAR UMT Forum AI Moderation Service',
        'model_loaded': _model_bundle is not None,
        'model_version': _model_bundle.get('version', 'unknown') if _model_bundle else None
    })

@app.route('/metrics', methods=['GET'])
def get_metrics():
    if not _model_bundle:
        return jsonify({'error': 'Model not loaded'}), 500
    return jsonify({
        'version': _model_bundle.get('version'),
        'metrics': _model_bundle.get('metrics', {}),
        'categories': _model_bundle.get('category_map', {})
    })

@app.route('/api/moderate', methods=['POST'])
def moderate():
    try:
        data = request.get_json(force=True, silent=True)
        if not data:
            return jsonify({
                'is_safe': False,
                'violations': [{'field': 'Request', 'category': 'Invalid', 'flagged_words': [], 'message': 'Invalid JSON body.'}],
                'remarks': 'Invalid request format.'
            }), 400

        title = str(data.get('title', '')).strip()
        content = str(data.get('content', '')).strip()
        images = data.get('images', [])

        if not isinstance(images, list):
            images = []

        result = moderate_post(title=title, content=content, images=images)
        return jsonify(result), 200

    except Exception as e:
        print(f"[API Error] /api/moderate: {e}")
        return jsonify({
            'is_safe': False,
            'violations': [{'field': 'System', 'category': 'Error', 'flagged_words': [], 'message': f"Moderation service error: {str(e)}"}],
            'remarks': 'Safety check failed due to server error. Please try again.'
        }), 500

if __name__ == '__main__':
    port = int(os.environ.get('PORT', 5005))
    print(f"Starting TAR UMT AI Moderation Microservice on http://127.0.0.1:{port}...")
    app.run(host='0.0.0.0', port=port, debug=False)

