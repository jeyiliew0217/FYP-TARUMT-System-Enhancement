import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';

final Map<String, Uint8List> _base64ImageCache = {};

Uint8List? _getOrDecodeBase64(String b64) {
  final cacheKey = b64.length > 256
      ? '${b64.length}_${b64.substring(0, 64)}_${b64.substring(b64.length - 64)}'
      : b64;
  if (_base64ImageCache.containsKey(cacheKey)) {
    return _base64ImageCache[cacheKey];
  }
  try {
    final bytes = base64Decode(b64);
    if (_base64ImageCache.length > 300) {
      _base64ImageCache.clear();
    }
    _base64ImageCache[cacheKey] = bytes;
    return bytes;
  } catch (_) {
    return null;
  }
}

Widget buildSafeImage(
  String url, {
  Key? key,
  double? height,
  double? width,
  BoxFit fit = BoxFit.cover,
}) {
  final cleanUrl = url.trim();

  if (cleanUrl.isEmpty) {
    return _fallbackContainer(height, width);
  }

  // Handle known broken placeholder base64 signature or explicit LOST markers
  if (cleanUrl == 'LOST' ||
      cleanUrl == 'LOST_NO_IMAGE' ||
      cleanUrl.contains('kLostPlaceholder') ||
      cleanUrl.contains('AAAWiElEQVR4nO3deXRTZcKA8ZulzdKmK')) {
    return _lostPlaceholderWidget(height, width);
  }

  if (cleanUrl.startsWith('http://') || cleanUrl.startsWith('https://')) {
    return Image.network(
      cleanUrl,
      key: key,
      height: height,
      width: width,
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => _fallbackContainer(height, width),
    );
  } else if (cleanUrl.startsWith('data:')) {
    try {
      final commaIndex = cleanUrl.indexOf(',');
      if (commaIndex != -1) {
        final b64 = cleanUrl.substring(commaIndex + 1).trim().replaceAll(RegExp(r'\s+'), '');
        final bytes = _getOrDecodeBase64(b64);
        if (bytes == null || bytes.length < 8) return _fallbackContainer(height, width);
        return Image.memory(
          bytes,
          key: key,
          height: height,
          width: width,
          fit: fit,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) => _lostPlaceholderWidget(height, width),
        );
      }
    } catch (e) {
      debugPrint('buildSafeImage base64Decode error: $e');
      return _lostPlaceholderWidget(height, width);
    }
  } else if (cleanUrl.startsWith('assets/')) {
    return Image.asset(
      cleanUrl,
      key: key,
      height: height,
      width: width,
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => _fallbackContainer(height, width),
    );
  } else if (cleanUrl.startsWith('/') || cleanUrl.startsWith('uploads/')) {
    final rel = cleanUrl.startsWith('/') ? cleanUrl.substring(1) : cleanUrl;
    final fullUrl = 'http://localhost/tarumt_api/$rel';
    return Image.network(
      fullUrl,
      key: key,
      height: height,
      width: width,
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => _fallbackContainer(height, width),
    );
  } else if (cleanUrl.length > 200) {
    // Fallback attempt for raw base64 without data: URI prefix
    try {
      final b64 = cleanUrl.replaceAll(RegExp(r'\s+'), '');
      final bytes = _getOrDecodeBase64(b64);
      if (bytes == null || bytes.length < 8) return _fallbackContainer(height, width);
      return Image.memory(
        bytes,
        key: key,
        height: height,
        width: width,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) => _lostPlaceholderWidget(height, width),
      );
    } catch (_) {
      return _lostPlaceholderWidget(height, width);
    }
  }

  return _fallbackContainer(height, width);
}

Widget _lostPlaceholderWidget(double? height, double? width) {
  final minDim = (height != null && width != null)
      ? (height < width ? height : width)
      : (height ?? width ?? 80.0);
  final isTiny = minDim < 48;
  final isSmall = minDim < 75;

  return Container(
    height: height,
    width: width,
    color: const Color(0xFFFEE2E2),
    alignment: Alignment.center,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inventory_2_outlined,
              color: const Color(0xFFDC2626),
              size: isTiny ? 14 : (isSmall ? 20 : 28),
            ),
            const SizedBox(height: 1),
            Text(
              'LOST',
              style: TextStyle(
                fontSize: isTiny ? 7.5 : (isSmall ? 9.5 : 12),
                fontWeight: FontWeight.w900,
                letterSpacing: 0.5,
                color: const Color(0xFFDC2626),
                height: 1.0,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _fallbackContainer(double? height, double? width) {
  final iconSize = (height != null && height < 50) ? (height * 0.45).clamp(12.0, 20.0) : 28.0;
  return Container(
    height: height,
    width: width,
    color: const Color(0xFFEDE6D6),
    alignment: Alignment.center,
    child: Icon(Icons.image, color: const Color(0xFF94A3B8), size: iconSize),
  );
}
