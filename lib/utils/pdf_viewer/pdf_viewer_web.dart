// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';

Future<bool> openPdfDocument({
  required Uint8List? bytes,
  required String? documentUrl,
  required String fileName,
  required String baseUrl,
}) async {
  if (bytes != null && bytes.isNotEmpty) {
    final lower = fileName.toLowerCase();
    final mime = lower.endsWith('.png')
        ? 'image/png'
        : (lower.endsWith('.jpg') || lower.endsWith('.jpeg')
            ? 'image/jpeg'
            : (lower.endsWith('.ics') ? 'text/calendar' : 'application/pdf'));
    final blob = html.Blob([bytes], mime);
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.window.open(url, '_blank');
    return true;
  }
  if (documentUrl != null && documentUrl.isNotEmpty) {
    final fullUrl = documentUrl.startsWith('http') ? documentUrl : '$baseUrl/$documentUrl';
    html.window.open(fullUrl, '_blank');
    return true;
  }
  return false;
}

Future<bool> downloadPdfDocument({
  required Uint8List? bytes,
  required String? documentUrl,
  required String fileName,
  required String baseUrl,
}) async {
  if (bytes != null && bytes.isNotEmpty) {
    final isIcs = fileName.toLowerCase().endsWith('.ics');
    final blob = html.Blob([bytes], isIcs ? 'text/calendar' : 'application/pdf');
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', fileName)
      ..style.display = 'none';
    html.document.body?.children.add(anchor);
    anchor.click();
    html.document.body?.children.remove(anchor);
    Future.delayed(const Duration(milliseconds: 1000), () {
      html.Url.revokeObjectUrl(url);
    });
    return true;
  }
  if (documentUrl != null && documentUrl.isNotEmpty) {
    final fullUrl = documentUrl.startsWith('http') ? documentUrl : '$baseUrl/$documentUrl';
    final anchor = html.AnchorElement(href: fullUrl)
      ..setAttribute('download', fileName)
      ..style.display = 'none';
    html.document.body?.children.add(anchor);
    anchor.click();
    html.document.body?.children.remove(anchor);
    return true;
  }
  return false;
}

