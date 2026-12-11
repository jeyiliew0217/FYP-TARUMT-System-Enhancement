import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const MethodChannel _fileChannel = MethodChannel('tarc.edu.my.tarumt_portal_1/file_utils');

String _detectMimeType(String fileName) {
  final lower = fileName.toLowerCase().trim();
  if (lower.endsWith('.ics')) return 'text/calendar';
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.bmp')) return 'image/bmp';
  return 'application/octet-stream';
}

String _sanitizeFileName(String fileName) {
  final base = fileName.split(RegExp(r'[/\\]')).last.trim();
  final clean = base.replaceAll(RegExp(r'[^a-zA-Z0-9_\.\- ()]'), '_');
  return clean.isEmpty ? 'document.pdf' : clean;
}

Future<bool> openPdfDocument({
  required Uint8List? bytes,
  required String? documentUrl,
  required String fileName,
  required String baseUrl,
}) async {
  Uint8List? data = bytes;
  if ((data == null || data.isEmpty) && documentUrl != null && documentUrl.isNotEmpty) {
    final fullUrl = documentUrl.startsWith('http') ? documentUrl : '$baseUrl/$documentUrl';
    try {
      final res = await http.get(Uri.parse(fullUrl)).timeout(const Duration(seconds: 20));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        data = res.bodyBytes;
      }
    } catch (e) {
      debugPrint('openPdfDocument download error ($fullUrl): $e');
    }
  }

  if (data == null || data.isEmpty) return false;

  final safeName = _sanitizeFileName(fileName);
  final mime = _detectMimeType(safeName);

  if (Platform.isAndroid) {
    try {
      final tempDir = await getTemporaryDirectory();
      final tempFile = File('${tempDir.path}/$safeName');
      await tempFile.writeAsBytes(data, flush: true);
      final opened = await _fileChannel.invokeMethod('openFile', {
        'filePath': tempFile.path,
        'mimeType': mime,
      });
      return opened == true;
    } catch (e) {
      debugPrint('Android openPdfDocument error: $e');
      return false;
    }
  }

  try {
    final tempDir = Directory.systemTemp;
    final tempFile = File('${tempDir.path}/$safeName');
    await tempFile.writeAsBytes(data, flush: true);
    if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', tempFile.path]);
      return true;
    } else if (Platform.isMacOS) {
      await Process.run('open', [tempFile.path]);
      return true;
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [tempFile.path]);
      return true;
    }
  } catch (e) {
    debugPrint('Desktop openPdfDocument error: $e');
  }
  return false;
}

Future<bool> downloadPdfDocument({
  required Uint8List? bytes,
  required String? documentUrl,
  required String fileName,
  required String baseUrl,
}) async {
  Uint8List? data = bytes;
  if ((data == null || data.isEmpty) && documentUrl != null && documentUrl.isNotEmpty) {
    final fullUrl = documentUrl.startsWith('http') ? documentUrl : '$baseUrl/$documentUrl';
    try {
      final res = await http.get(Uri.parse(fullUrl)).timeout(const Duration(seconds: 20));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        data = res.bodyBytes;
      }
    } catch (e) {
      debugPrint('downloadPdfDocument fetch error ($fullUrl): $e');
    }
  }

  if (data != null && data.isNotEmpty) {
    final safeName = _sanitizeFileName(fileName);
    final mime = _detectMimeType(safeName);
    if (Platform.isAndroid) {
      try {
        final res = await _fileChannel.invokeMethod('saveToDownloads', {
          'fileName': safeName,
          'bytes': data,
          'mimeType': mime,
        });
        if (res != null) return true;
      } catch (e) {
        debugPrint('Android downloadPdfDocument error: $e');
      }

      // Android fallback 1: public /storage/emulated/0/Download
      try {
        final publicDl = Directory('/storage/emulated/0/Download');
        if (publicDl.existsSync()) {
          final target = File('${publicDl.path}/$safeName');
          await target.writeAsBytes(data, flush: true);
          return true;
        }
      } catch (e) {
        debugPrint('Android direct download fallback error: $e');
      }

      // Android fallback 2: app downloads directory
      try {
        final appDl = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
        final target = File('${appDl.path}/$safeName');
        await target.writeAsBytes(data, flush: true);
        return true;
      } catch (e) {
        debugPrint('Android getDownloadsDirectory error: $e');
      }
      return false;
    }

    try {
      final location = await getSaveLocation(
        suggestedName: safeName,
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Document',
            extensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'ics'],
          ),
        ],
      );
      if (location != null) {
        final file = File(location.path);
        await file.writeAsBytes(data, flush: true);
        return true;
      }
    } catch (_) {}

    final userProfile = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (userProfile != null) {
      final dlDir = Directory('$userProfile/Downloads');
      if (dlDir.existsSync()) {
        final file = File('$userProfile/Downloads/$safeName');
        await file.writeAsBytes(data, flush: true);
        return true;
      }
    }
  }
  return false;
}
