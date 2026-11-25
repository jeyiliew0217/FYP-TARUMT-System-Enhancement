import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const MethodChannel _fileChannel = MethodChannel('tarc.edu.my.tarumt_portal_1/file_utils');

Future<void> openPdfDocument({
  required Uint8List? bytes,
  required String? documentUrl,
  required String fileName,
  required String baseUrl,
}) async {
  Uint8List? data = bytes;
  if ((data == null || data.isEmpty) && documentUrl != null && documentUrl.isNotEmpty) {
    final fullUrl = documentUrl.startsWith('http') ? documentUrl : '$baseUrl/$documentUrl';
    try {
      final res = await http.get(Uri.parse(fullUrl));
      if (res.statusCode == 200) data = res.bodyBytes;
    } catch (_) {}
  }

  if (data != null && data.isNotEmpty) {
    final mime = fileName.toLowerCase().endsWith('.ics') ? 'text/calendar' : 'application/pdf';
    if (Platform.isAndroid) {
      try {
        final tempDir = await getTemporaryDirectory();
        final tempFile = File('${tempDir.path}/$fileName');
        await tempFile.writeAsBytes(data);
        await _fileChannel.invokeMethod('openFile', {
          'filePath': tempFile.path,
          'mimeType': mime,
        });
        return;
      } catch (e) {
        debugPrint('Android openPdfDocument error: $e');
      }
    }

    final tempDir = Directory.systemTemp;
    final tempFile = File('${tempDir.path}/$fileName');
    await tempFile.writeAsBytes(data);
    if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', tempFile.path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [tempFile.path]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [tempFile.path]);
    }
  }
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
      final res = await http.get(Uri.parse(fullUrl));
      if (res.statusCode == 200) data = res.bodyBytes;
    } catch (_) {}
  }

  if (data != null && data.isNotEmpty) {
    final mime = fileName.toLowerCase().endsWith('.ics') ? 'text/calendar' : 'application/pdf';
    if (Platform.isAndroid) {
      try {
        final res = await _fileChannel.invokeMethod('saveToDownloads', {
          'fileName': fileName,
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
          final target = File('${publicDl.path}/$fileName');
          await target.writeAsBytes(data);
          return true;
        }
      } catch (e) {
        debugPrint('Android direct download fallback error: $e');
      }

      // Android fallback 2: app downloads directory
      try {
        final appDl = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
        final target = File('${appDl.path}/$fileName');
        await target.writeAsBytes(data);
        return true;
      } catch (e) {
        debugPrint('Android getDownloadsDirectory error: $e');
      }
      return false;
    }

    try {
      final location = await getSaveLocation(
        suggestedName: fileName,
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'PDF Document',
            extensions: ['pdf'],
            mimeTypes: ['application/pdf'],
          ),
        ],
      );
      if (location != null) {
        final file = File(location.path);
        await file.writeAsBytes(data);
        return true;
      }
    } catch (_) {}

    final userProfile = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (userProfile != null) {
      final dlDir = Directory('$userProfile/Downloads');
      if (dlDir.existsSync()) {
        final file = File('$userProfile/Downloads/$fileName');
        await file.writeAsBytes(data);
        return true;
      }
    }
  }
  return false;
}
