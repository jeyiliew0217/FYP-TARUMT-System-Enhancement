"""
TAR UMT Forum AI Moderation - OCR & Image Text Extraction Service
Extracts text from images (Base64 data URIs or files) using Windows Native OCR Engine.
"""

import os
import re
import json
import base64
import tempfile
import subprocess
from PIL import Image
import io

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
WIN_OCR_SCRIPT = os.path.join(BASE_DIR, 'win_ocr.ps1')

def extract_text_from_base64_image(data_uri_or_base64: str) -> str:
    """
    Decodes a base64 image (data:image/...;base64,xxxx or raw base64)
    and uses the Windows OCR engine to extract text.
    """
    try:
        # Strip data URI header if present
        if 'base64,' in data_uri_or_base64:
            base64_str = data_uri_or_base64.split('base64,')[1].strip()
        else:
            base64_str = data_uri_or_base64.strip()

        image_bytes = base64.b64decode(base64_str)
        pil_img = Image.open(io.BytesIO(image_bytes))

        # Downscale for high-speed OCR (800px is ideal for OCR readability while running 5x faster)
        if max(pil_img.size) > 800:
            pil_img.thumbnail((800, 800))

        # Save to temporary PNG file for OCR processing
        with tempfile.NamedTemporaryFile(suffix='.png', delete=False) as tmp:
            tmp_path = tmp.name

        pil_img.save(tmp_path, format='PNG')

        # Run native PowerShell OCR
        cmd = [
            'powershell',
            '-NoProfile',
            '-ExecutionPolicy', 'Bypass',
            '-File', WIN_OCR_SCRIPT,
            '-ImagePath', tmp_path
        ]
        
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        
        # Clean up temporary image
        try:
            if os.path.exists(tmp_path):
                os.remove(tmp_path)
        except Exception:
            pass

        if proc.returncode == 0 and proc.stdout.strip():
            data = json.loads(proc.stdout.strip())
            if data.get('success'):
                return data.get('text', '').strip()
        
        return ''
    except Exception as e:
        print(f"[OCR Error]: {e}")
        return ''

def extract_text_from_file(image_path: str) -> str:
    """Extracts text directly from an image file path."""
    try:
        abs_path = os.path.abspath(image_path)
        if not os.path.exists(abs_path):
            return ''

        cmd = [
            'powershell',
            '-NoProfile',
            '-ExecutionPolicy', 'Bypass',
            '-File', WIN_OCR_SCRIPT,
            '-ImagePath', abs_path
        ]
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        if proc.returncode == 0 and proc.stdout.strip():
            data = json.loads(proc.stdout.strip())
            if data.get('success'):
                return data.get('text', '').strip()
        return ''
    except Exception as e:
        print(f"[OCR Error file]: {e}")
        return ''

