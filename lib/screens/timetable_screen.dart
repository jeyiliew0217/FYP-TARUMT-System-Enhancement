import 'dart:async';
import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/leave_application.dart';
import 'package:tarumt_portal_1/models/replacement_application.dart';
import 'package:tarumt_portal_1/models/timetable_slot.dart';
import 'package:tarumt_portal_1/screens/apply_replacement_screen.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/firebase_realtime_service.dart';
import 'package:tarumt_portal_1/services/device_notification_service.dart';
import 'package:tarumt_portal_1/services/replacement_notification_service.dart';
import 'package:tarumt_portal_1/services/timetable_export_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/utils/academic_calendar.dart';
import 'package:tarumt_portal_1/utils/pdf_viewer/pdf_viewer.dart';
import 'package:tarumt_portal_1/utils/tarumt_logo_bytes.dart';
import 'package:url_launcher/url_launcher.dart';

class TimetableScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;

  const TimetableScreen({
    super.key,
    required this.user,
    required this.theme,
  });

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  late String _activeDay;
  late int _activeWeek;
  String _view = 'daily'; // 'daily', 'weekly', 'replacement', 'leave'
  String _replacementFilterStatus = 'All'; // 'All', 'Pending', 'Approved', 'Rejected', 'Cancelled'
  List<ReplacementApplication> _replacements = [];
  Map<String, List<TimetableSlot>> _userTimetable = {};
  bool _isLoadingTimetable = true;

  // Leave Applications state for student
  List<LeaveApplication> _leaveApplications = [];
  final Map<String, String> _leaveDocumentDataCache = {};
  bool _isLoadingLeaves = false;
  String _leaveFilterStatus = 'All'; // 'All', 'Pending', 'Approved', 'Rejected'
  StreamSubscription<List<LeaveApplication>>? _leaveSubscription;

  int _getLeaveStatusCount(String tab) {
    if (tab == 'All') return _leaveApplications.length;
    return _leaveApplications.where((l) {
      final s = l.status.trim().toLowerCase();
      if (tab == 'Pending') return s.contains('pending');
      if (tab == 'Approved') return s.contains('approved');
      if (tab == 'Rejected') return s.contains('rejected');
      return false;
    }).length;
  }

  List<LeaveApplication> get _displayedLeaveApplications {
    if (_leaveFilterStatus == 'All') return _leaveApplications;
    return _leaveApplications.where((l) {
      final s = l.status.trim().toLowerCase();
      if (_leaveFilterStatus == 'Pending') return s.contains('pending');
      if (_leaveFilterStatus == 'Approved') return s.contains('approved');
      if (_leaveFilterStatus == 'Rejected') return s.contains('rejected');
      return false;
    }).toList();
  }

  Future<void> _fetchLeaveApplications() async {
    if (widget.user.isStaff) return;
    setState(() => _isLoadingLeaves = true);
    try {
      final raw = await ApiService.getStudentLeaveApplications(studentId: widget.user.id);
      if (mounted) {
        final parsed = raw
            .map((item) => LeaveApplication.fromJson(item as Map<String, dynamic>))
            .toList();
        for (final l in parsed) {
          if (l.documentData != null && l.documentData!.trim().isNotEmpty) {
            _leaveDocumentDataCache[l.id] = l.documentData!.trim();
          }
        }
        setState(() {
          _leaveApplications = parsed;
          _isLoadingLeaves = false;
        });
        // Auto-sync into Firestore so the `leave_applications` collection appears in Firebase Console!
        FirebaseRealtimeService.syncLeavesToFirestore(parsed);
        return;
      }
    } catch (e) {
      debugPrint('Error fetching student leave applications: $e');
    }
    if (mounted) {
      setState(() {
        _leaveApplications = [];
        _isLoadingLeaves = false;
      });
    }
  }

  int _getStatusCount(String tab) {
    if (tab == 'All') return _replacements.length;
    return _replacements.where((r) {
      final s = r.status.trim().toLowerCase();
      if (tab == 'Pending') return s.contains('pending');
      if (tab == 'Approved') return s == 'approved' || (s.contains('approved') && !s.contains('pending'));
      if (tab == 'Rejected') return s.contains('rejected');
      if (tab == 'Cancelled') return s.contains('cancel');
      return false;
    }).length;
  }

  List<ReplacementApplication> get _displayedReplacements {
    final list = (_replacementFilterStatus == 'All')
        ? List<ReplacementApplication>.from(_replacements)
        : _replacements.where((r) {
            final s = r.status.trim().toLowerCase();
            if (_replacementFilterStatus == 'Pending') return s.contains('pending');
            if (_replacementFilterStatus == 'Approved') return s == 'approved' || (s.contains('approved') && !s.contains('pending'));
            if (_replacementFilterStatus == 'Rejected') return s.contains('rejected');
            if (_replacementFilterStatus == 'Cancelled') return s.contains('cancel');
            return false;
          }).toList();

    // Sort strictly by updated_at descending (current updated on the top)
    list.sort((a, b) {
      final uA = (a.updatedAt != null && a.updatedAt!.trim().isNotEmpty)
          ? a.updatedAt!.trim()
          : (a.createdAt?.trim() ?? '');
      final uB = (b.updatedAt != null && b.updatedAt!.trim().isNotEmpty)
          ? b.updatedAt!.trim()
          : (b.createdAt?.trim() ?? '');
      if (uA.isNotEmpty && uB.isNotEmpty && uA != uB) {
        return uB.compareTo(uA);
      }
      if (uB.isNotEmpty && uA.isEmpty) return 1;
      if (uA.isNotEmpty && uB.isEmpty) return -1;
      return b.id.compareTo(a.id);
    });

    return list;
  }

  bool _isLikelyFileName(String? name) {
    if (name == null || name.trim().isEmpty) return false;
    final n = name.trim().toLowerCase();
    if (n == 'approved' || n == 'pending' || n == 'rejected' || n == 'cancelled' || n == 'unreviewed') {
      return false;
    }
    return n.contains('.');
  }

  String _getPdfSize(ReplacementApplication rep) {
    if (rep.documentData != null && rep.documentData!.trim().isNotEmpty) {
      final rawBase64 = rep.documentData!.contains(',')
          ? rep.documentData!.split(',').last
          : rep.documentData!;
      final bytesLen = (rawBase64.replaceAll(RegExp(r'\s+'), '').length * 3 / 4).round();
      if (bytesLen > 1024 * 1024) {
        return '${(bytesLen / (1024 * 1024)).toStringAsFixed(2)} MB';
      } else {
        return '${(bytesLen / 1024).toStringAsFixed(1)} KB';
      }
    }
    return 'Stored in DB';
  }

  bool _isImageFile(String? fileName) {
    if (fileName == null || fileName.isEmpty) return false;
    final lower = fileName.toLowerCase().trim();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp');
  }

  Uint8List? _decodeBase64Bytes(String? rawData) {
    if (rawData == null || rawData.trim().isEmpty) return null;
    try {
      var raw = rawData.trim();
      if (raw.contains(',')) {
        raw = raw.split(',').last;
      }
      raw = raw.replaceAll(RegExp(r'\s+'), '');
      if (raw.isEmpty) return null;
      return base64Decode(base64.normalize(raw));
    } catch (e) {
      debugPrint('Base64 decode error: $e');
      return null;
    }
  }

  Uint8List? _getImageBytes(ReplacementApplication rep) {
    return _decodeBase64Bytes(rep.documentData);
  }

  String? _getDocumentNetworkUrl(ReplacementApplication rep) {
    String? path = rep.documentUrl?.trim();
    if (path == null || path.isEmpty) {
      final rawFile = (rep.fileName != null && rep.fileName!.trim().isNotEmpty)
          ? rep.fileName!.trim()
          : (rep.pdfDocument != null && rep.pdfDocument!.trim().isNotEmpty
              ? rep.pdfDocument!.trim()
              : null);
      if (rawFile != null && rep.id.trim().isNotEmpty) {
        final safeName = rawFile.replaceAll(RegExp(r'[^a-zA-Z0-9_\.-]'), '_');
        path = 'uploads/documents/${rep.id}_$safeName';
      }
    }
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    return '${ApiService.baseUrl}/$cleanPath';
  }

  Future<({Uint8List? bytes, String? url})> _resolveReplacementDocumentSource(
    ReplacementApplication rep,
  ) async {
    Uint8List? bytes = _getImageBytes(rep);
    String? docUrl = _getDocumentNetworkUrl(rep);

    if (bytes == null && rep.id.trim().isNotEmpty) {
      final detail = await ApiService.getReplacementRequestDetail(rep.id);
      if (detail != null) {
        final fetchedData = detail['document_data']?.toString();
        bytes = _decodeBase64Bytes(fetchedData);
        final fetchedUrl = detail['document_url']?.toString().trim();
        if (fetchedUrl != null && fetchedUrl.isNotEmpty) {
          docUrl = fetchedUrl.startsWith('http')
              ? fetchedUrl
              : '${ApiService.baseUrl}/${fetchedUrl.startsWith('/') ? fetchedUrl.substring(1) : fetchedUrl}';
        }
      }
    }
    return (bytes: bytes, url: docUrl);
  }

  Future<void> _openReplacementDocument(ReplacementApplication rep) async {
    final fileName = rep.fileName ?? rep.pdfDocument ?? 'Supporting_Document.pdf';
    Uint8List? bytes = _getImageBytes(rep);
    String? docUrl = _getDocumentNetworkUrl(rep);

    bool opened = await openPdfDocument(
      bytes: bytes,
      documentUrl: docUrl,
      fileName: fileName,
      baseUrl: ApiService.baseUrl,
    );

    if (!opened) {
      final resolved = await _resolveReplacementDocumentSource(rep);
      bytes = resolved.bytes;
      docUrl = resolved.url;
      opened = await openPdfDocument(
        bytes: bytes,
        documentUrl: docUrl,
        fileName: fileName,
        baseUrl: ApiService.baseUrl,
      );
    }

    if (!opened && docUrl != null && docUrl.isNotEmpty) {
      try {
        final uri = Uri.parse(docUrl);
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (e) {
        debugPrint('launchUrl fallback error: $e');
      }
    }

    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text('Unable to open $fileName. Please try downloading it instead.'),
        ),
      );
    }
  }

  Future<void> _downloadReplacementDocument(ReplacementApplication rep) async {
    final fileName = rep.fileName ?? rep.pdfDocument ?? 'Supporting_Document.pdf';
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF0F1F3D),
          content: Text('Downloading $fileName...'),
          duration: const Duration(seconds: 1),
        ),
      );
    }

    Uint8List? bytes = _getImageBytes(rep);
    String? docUrl = _getDocumentNetworkUrl(rep);

    bool success = await downloadPdfDocument(
      bytes: bytes,
      documentUrl: docUrl,
      fileName: fileName,
      baseUrl: ApiService.baseUrl,
    );

    if (!success) {
      final resolved = await _resolveReplacementDocumentSource(rep);
      success = await downloadPdfDocument(
        bytes: resolved.bytes,
        documentUrl: resolved.url,
        fileName: fileName,
        baseUrl: ApiService.baseUrl,
      );
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: success ? const Color(0xFF166534) : const Color(0xFFDC2626),
          content: Text(
            success
                ? 'Saved $fileName to Downloads.'
                : 'Could not download $fileName. File not found on server.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Widget _buildImageWidget(
    ReplacementApplication rep, {
    double? height,
    double? width,
    BoxFit fit = BoxFit.cover,
    bool isThumbnail = false,
  }) {
    final bytes = _getImageBytes(rep);
    if (bytes != null) {
      return Image.memory(
        bytes,
        height: height,
        width: width,
        fit: fit,
        errorBuilder: (context, error, stackTrace) => _buildImageFallback(rep, isThumbnail: isThumbnail),
      );
    }

    final netUrl = _getDocumentNetworkUrl(rep);
    if (netUrl != null) {
      return Image.network(
        netUrl,
        height: height,
        width: width,
        fit: fit,
        errorBuilder: (context, error, stackTrace) => _buildImageFallback(rep, isThumbnail: isThumbnail),
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return Container(
            height: height ?? (isThumbnail ? 140 : 200),
            width: width ?? double.infinity,
            color: const Color(0xFFF1F5F9),
            child: const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        },
      );
    }

    return _buildImageFallback(rep, isThumbnail: isThumbnail);
  }

  Widget _buildImageFallback(ReplacementApplication rep, {required bool isThumbnail}) {
    return Container(
      width: double.infinity,
      height: isThumbnail ? 120 : 180,
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.image_outlined, size: isThumbnail ? 28 : 42, color: const Color(0xFF94A3B8)),
          const SizedBox(height: 6),
          Text(
            rep.fileName ?? 'Uploaded Image',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          Text(
            isThumbnail ? 'Tap to view full image details' : 'Stored in MySQL DB replacement_class_requests',
            style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  void _viewSupportingDocument(ReplacementApplication rep) {
    final fileName = rep.fileName ?? 'Supporting_Document.pdf';
    final isImage = _isImageFile(fileName);
    final isPdf = fileName.toLowerCase().endsWith('.pdf');

    final bool hasData = rep.documentData != null && rep.documentData!.trim().isNotEmpty;
    final bool hasUrl = rep.documentUrl != null && rep.documentUrl!.trim().isNotEmpty;

    String fileSizeStr = 'Stored in MySQL DB';
    if (hasData) {
      final rawBase64 = rep.documentData!.contains(',')
          ? rep.documentData!.split(',').last
          : rep.documentData!;
      final bytesLen = (rawBase64.replaceAll(RegExp(r'\s+'), '').length * 3 / 4).round();
      if (bytesLen > 1024 * 1024) {
        fileSizeStr = '${(bytesLen / (1024 * 1024)).toStringAsFixed(2)} MB';
      } else {
        fileSizeStr = '${(bytesLen / 1024).toStringAsFixed(1)} KB';
      }
    } else if (hasUrl) {
      fileSizeStr = 'Server file: ${rep.documentUrl}';
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isPdf
                    ? const Color(0xFFFEE2E2)
                    : (isImage ? const Color(0xFFDCFCE7) : const Color(0xFFEFF6FF)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                isPdf
                    ? Icons.picture_as_pdf_rounded
                    : (isImage ? Icons.image_rounded : Icons.description_rounded),
                color: isPdf
                    ? const Color(0xFFDC2626)
                    : (isImage ? const Color(0xFF16A34A) : const Color(0xFF2563EB)),
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isPdf ? 'PDF Document Details' : (isImage ? 'Image Document View' : 'Supporting Document'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F1F3D)),
                  ),
                  Text(
                    '${rep.id}  ·  ${rep.course}',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // If it's an image: render the actual image with pinch-to-zoom & action buttons
                if (isImage) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 320),
                      color: const Color(0xFFF1F5F9),
                      child: InteractiveViewer(
                        minScale: 1.0,
                        maxScale: 4.0,
                        child: _buildImageWidget(
                          rep,
                          fit: BoxFit.contain,
                          isThumbnail: false,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _openReplacementDocument(rep),
                          icon: const Icon(Icons.open_in_new_rounded, size: 14),
                          label: const Text('Open Image', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _downloadReplacementDocument(rep),
                          icon: const Icon(Icons.download_rounded, size: 14, color: Color(0xFF166534)),
                          label: const Text('Download', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF166534))),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFBBF7D0)),
                            backgroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                // If it's a PDF: render interactive PDF Review Box with Open & Download
                if (isPdf) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFECDD3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFFECDD3)),
                              ),
                              child: const Icon(Icons.picture_as_pdf_rounded, size: 28, color: Color(0xFFDC2626)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    fileName,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF991B1B)),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Adobe PDF Document  ·  $fileSizeStr',
                                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _openReplacementDocument(rep),
                                icon: const Icon(Icons.open_in_new_rounded, size: 14),
                                label: const Text('Open PDF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFDC2626),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 9),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _downloadReplacementDocument(rep),
                                icon: const Icon(Icons.download_rounded, size: 14, color: Color(0xFF991B1B)),
                                label: const Text('Download PDF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF991B1B))),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: Color(0xFFFECDD3)),
                                  backgroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 9),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // Document metadata card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF8F5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE5DEC9)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isPdf
                                ? Icons.picture_as_pdf_outlined
                                : (isImage ? Icons.image_outlined : Icons.file_present_outlined),
                            size: 18,
                            color: isPdf ? const Color(0xFFDC2626) : const Color(0xFF2563EB),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              fileName,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F1F3D),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 16, color: Color(0xFFE5DEC9)),
                      _buildDocMetaRow('File Type', isPdf ? 'Adobe PDF Document (.pdf)' : (isImage ? 'Image File' : 'Document')),
                      _buildDocMetaRow('File Size', fileSizeStr),
                      _buildDocMetaRow('Storage', 'MySQL DB: replacement_class_requests (document_data)'),
                      _buildDocMetaRow('Request ID', rep.id),
                      _buildDocMetaRow('Course', rep.course),
                      _buildDocMetaRow('Original Date', '${rep.origWeek != null ? "${rep.origWeek}, " : ""}${rep.origDate}'),
                      _buildDocMetaRow('Replacement', '${rep.replacementDate} (${TimetableExportService.formatClassTimeRange(rep.replacementTime)})'),
                      _buildDocMetaRow('Venue', rep.venue),
                      _buildDocMetaRow('Status', rep.status),
                      _buildDocMetaRow('Reviewed By', rep.reviewedBy ?? (rep.status == 'Pending' ? 'Unreviewed' : 'Admin')),
                      if (rep.remarks != null && rep.remarks!.trim().isNotEmpty)
                        _buildDocMetaRow('Admin Remarks', rep.remarks!),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Green verification badge
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Row(
                    children: const [
                      Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF16A34A)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Document verified & stored in MySQL database table replacement_class_requests',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildDocMetaRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 11, color: Color(0xFF0F1F3D), fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmCancelApplication(ReplacementApplication rep) async {
    final shouldCancel = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Cancel Replacement Application?'),
        content: Text(
          'Are you sure you want to cancel the replacement request for ${rep.course} (${rep.replacementDate})?\n\nThe application will remain stored in the database with status "Cancelled".',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Application'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Yes, Cancel Request'),
          ),
        ],
      ),
    );

    if (shouldCancel == true) {
      setState(() {
        final idx = _replacements.indexWhere((r) => r.id == rep.id);
        if (idx != -1) {
          _replacements[idx] = rep.copyWith(status: 'Cancelled');
        }
      });

      await ApiService.cancelReplacementRequest(requestId: rep.id);
      await FirebaseRealtimeService.cancelReplacementRequest(rep.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF0F1F3D),
            content: Text('Replacement request ${rep.id} has been cancelled.'),
          ),
        );
      }
    }
  }

  StreamSubscription<List<ReplacementApplication>>? _repSubscription;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _activeWeek = getCurrentSemesterWeek(now);
    _activeDay = getCurrentDayName(now);
    _fetchTimetable();
    if (widget.user.isStudent) {
      _fetchLeaveApplications();
      _startListeningLeaveApplications();
    }
    _startListeningReplacements();
  }

  void _startListeningLeaveApplications() {
    if (widget.user.isStaff) return;
    _leaveSubscription?.cancel();
    _leaveSubscription = FirebaseRealtimeService.streamLeaveApplications(
      studentId: widget.user.id,
    ).listen((leaves) {
      if (mounted) {
        final existingById = {for (final l in _leaveApplications) l.id: l};
        final merged = leaves.map((l) {
          final hasIncomingData = l.documentData != null && l.documentData!.trim().isNotEmpty;
          if (hasIncomingData) {
            _leaveDocumentDataCache[l.id] = l.documentData!.trim();
            return l;
          }
          final cachedData = _leaveDocumentDataCache[l.id] ?? existingById[l.id]?.documentData;
          if (cachedData != null && cachedData.trim().isNotEmpty) {
            return LeaveApplication(
              id: l.id,
              studentId: l.studentId,
              studentName: l.studentName,
              startDate: l.startDate,
              endDate: l.endDate,
              reasonCategory: l.reasonCategory,
              reason: l.reason,
              status: l.status,
              supportingDocument: l.supportingDocument,
              documentData: cachedData,
              adminRemarks: l.adminRemarks,
              createdAt: l.createdAt,
              updatedAt: l.updatedAt,
            );
          }
          return l;
        }).toList();

        setState(() {
          _leaveApplications = merged;
          _isLoadingLeaves = false;
        });
      }
    }, onError: (e) {
      debugPrint('Firestore leave stream notice: $e');
    });
  }

  List<ReplacementApplication> _deduplicateReplacements(List<ReplacementApplication> list) {
    final Map<String, ReplacementApplication> map = {};
    for (final r in list) {
      final key = '${r.slotId}_${r.weekNumber}_${r.courseCode}_${r.replacementDate}_${r.replacementTime}';
      if (!map.containsKey(key)) {
        map[key] = r;
      } else {
        final existing = map[key]!;
        // Prefer official request ID (REQ...) over timestamp ID, while preserving any documentData/documentUrl
        final preferIncoming = r.id.startsWith('REQ0') && !existing.id.startsWith('REQ0');
        final primary = preferIncoming ? r : existing;
        final secondary = preferIncoming ? existing : r;
        final mergedDocData = (primary.documentData != null && primary.documentData!.trim().isNotEmpty)
            ? primary.documentData
            : secondary.documentData;
        final mergedDocUrl = (primary.documentUrl != null && primary.documentUrl!.trim().isNotEmpty)
            ? primary.documentUrl
            : secondary.documentUrl;
        final mergedFileName = (primary.fileName != null && primary.fileName!.trim().isNotEmpty)
            ? primary.fileName
            : secondary.fileName;
        map[key] = primary.copyWith(
          documentData: mergedDocData,
          documentUrl: mergedDocUrl,
          fileName: mergedFileName,
        );
      }
    }
    final deduped = map.values.toList();
    deduped.sort((a, b) {
      final uA = (a.updatedAt != null && a.updatedAt!.trim().isNotEmpty)
          ? a.updatedAt!.trim()
          : (a.createdAt?.trim() ?? '');
      final uB = (b.updatedAt != null && b.updatedAt!.trim().isNotEmpty)
          ? b.updatedAt!.trim()
          : (b.createdAt?.trim() ?? '');
      if (uA.isNotEmpty && uB.isNotEmpty && uA != uB) {
        return uB.compareTo(uA); // Current updated will be on top!
      }
      if (uB.isNotEmpty && uA.isEmpty) return 1;
      if (uA.isNotEmpty && uB.isEmpty) return -1;
      return b.id.compareTo(a.id);
    });
    return deduped;
  }

  String _getOriginalVenue(ReplacementApplication rep) {
    if (rep.origVenue != null && rep.origVenue!.trim().isNotEmpty) {
      return rep.origVenue!;
    }
    // Lookup from _userTimetable by slotId if present
    for (final entry in _userTimetable.entries) {
      for (final slot in entry.value) {
        if (slot.slotId == rep.slotId && slot.room.trim().isNotEmpty) {
          return slot.room;
        }
      }
    }
    return '';
  }

  void _startListeningReplacements() {
    _repSubscription?.cancel();
    _repSubscription = FirebaseRealtimeService.streamReplacementRequests(
      userId: widget.user.isStaff ? widget.user.id : null,
    ).listen((replacements) {
      if (mounted) {
        List<ReplacementApplication> filtered = replacements;
        if (widget.user.isStudent && _userTimetable.isNotEmpty) {
          final enrolledCourses = _userTimetable.values
              .expand((slots) => slots)
              .map((s) => s.subject.split(' ').first.trim().toUpperCase())
              .toSet();
          final enrolledSlotIds = _userTimetable.values
              .expand((slots) => slots)
              .map((s) => s.slotId)
              .where((id) => id != null && id.isNotEmpty)
              .map((id) => id!)
              .toSet();

          DeviceNotificationService().updateStudentEnrolments(
            courseCodes: enrolledCourses,
            slotIds: enrolledSlotIds,
          );

          filtered = replacements.where((r) {
            final repCourseCode = (r.courseCode != null && r.courseCode!.trim().isNotEmpty)
                ? r.courseCode!.trim().toUpperCase()
                : r.course.split(' ').first.trim().toUpperCase();
            final hasSlotId = r.slotId != null && r.slotId!.trim().isNotEmpty;
            return hasSlotId
                ? enrolledSlotIds.contains(r.slotId!.trim())
                : enrolledCourses.contains(repCourseCode);
          }).toList();
        }

        final existingById = {for (final r in _replacements) r.id: r};
        final enrichedFiltered = filtered.map((r) {
          final existing = existingById[r.id];
          if (existing == null) return r;
          final mergedDocData = (r.documentData != null && r.documentData!.trim().isNotEmpty)
              ? r.documentData
              : existing.documentData;
          final mergedDocUrl = (r.documentUrl != null && r.documentUrl!.trim().isNotEmpty)
              ? r.documentUrl
              : existing.documentUrl;
          return r.copyWith(
            documentData: mergedDocData,
            documentUrl: mergedDocUrl,
          );
        }).toList();

        setState(() {
          _replacements = _deduplicateReplacements(enrichedFiltered);
        });
        final todayName = DateFormat('EEEE').format(DateTime.now());
        final todayTimetableSlots = _userTimetable[todayName] ?? [];
        ReplacementNotificationService().checkAndNotifyTodayClasses(
          todaySlots: todayTimetableSlots,
          todayReplacements: _replacements,
          user: widget.user,
        );
      }
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _repSubscription?.cancel();
    _leaveSubscription?.cancel();
    super.dispose();
  }

  Future<void> _fetchTimetable() async {
    setState(() => _isLoadingTimetable = true);
    try {
      final slotsFuture = widget.user.isStudent
          ? ApiService.getStudentTimetable(studentId: widget.user.id)
          : ApiService.getStaffTimetable(staffId: widget.user.id);
      final repsFuture = ApiService.getReplacementRequests(userId: widget.user.id);

      final results = await Future.wait([slotsFuture, repsFuture]);
      final apiSlots = results[0];
      final repList = results[1];

      if (widget.user.isStudent) {
        _fetchLeaveApplications();
      }

      final Map<String, List<TimetableSlot>> mapped = {
        for (final day in kWeekDays) day: [],
      };

      for (final item in apiSlots) {
        final day = item['day_of_week'] as String? ?? 'Monday';
        final slot = TimetableSlot.fromJson(item as Map<String, dynamic>);
        mapped[day]?.add(slot);
      }

      final dbReps = repList
          .map((r) => ReplacementApplication.fromJson(r as Map<String, dynamic>))
          .toList();

      var mergedReps = _deduplicateReplacements([...dbReps, ..._replacements]);
      if (widget.user.isStudent) {
        final enrolledCourses = mapped.values
            .expand((slots) => slots)
            .map((s) => s.subject.split(' ').first.trim().toUpperCase())
            .toSet();
        final enrolledSlotIds = mapped.values
            .expand((slots) => slots)
            .map((s) => s.slotId)
            .where((id) => id != null && id.isNotEmpty)
            .toSet();
        mergedReps = mergedReps.where((r) {
          final repCourseCode = (r.courseCode != null && r.courseCode!.trim().isNotEmpty)
              ? r.courseCode!.trim().toUpperCase()
              : r.course.split(' ').first.trim().toUpperCase();
          final hasSlotId = r.slotId != null && r.slotId!.trim().isNotEmpty;
          return hasSlotId
              ? enrolledSlotIds.contains(r.slotId!.trim())
              : enrolledCourses.contains(repCourseCode);
        }).toList();
      }

      if (mounted) {
        setState(() {
          _userTimetable = mapped;
          _replacements = mergedReps;
          _isLoadingTimetable = false;
        });
        return;
      }
    } catch (e) {
      debugPrint('Error fetching timetable: $e');
    }

    if (mounted) {
      setState(() {
        _userTimetable = {for (final day in kWeekDays) day: []};
        _isLoadingTimetable = false;
      });
    }
  }

  ReplacementApplication? _getPendingReplacementForSlot(dynamic slot, String day, int week) {
    for (final rep in _replacements) {
      final s = rep.status.trim().toLowerCase();
      final isPending = s == 'pending' || (s.contains('pending') && !s.contains('cancel'));
      if (!isPending) continue;

      final repWeek = rep.weekNumber;
      final origWeekStr = rep.origWeek ?? '';
      final matchesWeek = (repWeek == week) || origWeekStr.contains('Week $week');
      if (!matchesWeek) continue;

      final slotId = slot is TimetableSlot ? slot.slotId : (slot is WeekScheduleSlot ? slot.slotId : null);
      final slotSubject = slot is TimetableSlot ? slot.subject : (slot is WeekScheduleSlot ? slot.subject : '');
      final slotTime = slot is TimetableSlot ? slot.time : (slot is WeekScheduleSlot ? slot.time : '');

      final matchesSlotId = (rep.slotId != null && slotId != null && rep.slotId == slotId);
      final matchesSubject = rep.course.toLowerCase().contains(slotSubject.toLowerCase().split(' ').first);
      final matchesTime = rep.origTime.trim() == slotTime.trim();
      final matchesDay = rep.origDate.toLowerCase().contains(day.toLowerCase());

      if (matchesSlotId || (matchesSubject && matchesTime && matchesDay)) {
        return rep;
      }
    }
    return null;
  }

  ReplacementApplication? _getApprovedReplacementForSlot(dynamic slot, String day, int week) {
    for (final rep in _replacements) {
      final s = rep.status.trim().toLowerCase();
      final isApproved = s == 'approved';
      if (!isApproved) continue;

      final repWeek = rep.weekNumber;
      final origWeekStr = rep.origWeek ?? '';
      final matchesWeek = (repWeek == week) || origWeekStr.contains('Week $week');
      if (!matchesWeek) continue;

      final slotId = slot is TimetableSlot ? slot.slotId : (slot is WeekScheduleSlot ? slot.slotId : null);
      final slotSubject = slot is TimetableSlot ? slot.subject : (slot is WeekScheduleSlot ? slot.subject : '');
      final slotTime = slot is TimetableSlot ? slot.time : (slot is WeekScheduleSlot ? slot.time : '');

      final matchesSlotId = (rep.slotId != null && slotId != null && rep.slotId == slotId);
      final matchesSubject = rep.course.toLowerCase().contains(slotSubject.toLowerCase().split(' ').first);
      final matchesTime = rep.origTime.trim() == slotTime.trim();
      final matchesDay = rep.origDate.toLowerCase().contains(day.toLowerCase());

      if (matchesSlotId || (matchesSubject && matchesTime && matchesDay)) {
        return rep;
      }
    }
    return null;
  }


  Future<void> _openSlotModal(TimetableSlot slot, String day) async {
    if (!widget.user.isStaff) return;

    final fixedWeek = _activeWeek;
    if (isClassPassed(fixedWeek, day, slot.time)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('Cannot apply replacement for classes that have already passed.'),
        ),
      );
      return;
    }

    if (isClassOngoing(fixedWeek, day, slot.time)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('Cannot apply replacement for classes that are currently ongoing.'),
        ),
      );
      return;
    }

    final pendingRep = _getPendingReplacementForSlot(slot, day, fixedWeek);
    if (pendingRep != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFD97706),
          content: Text('A replacement application (${pendingRep.id}) for this class session is already pending review.'),
        ),
      );
      return;
    }

    final approvedRep = _getApprovedReplacementForSlot(slot, day, fixedWeek);
    if (approvedRep != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF475569),
          content: Text('This class session already has an approved replacement (${approvedRep.id}). It cannot be replaced again.'),
        ),
      );
      return;
    }

    final newApp = await Navigator.push<ReplacementApplication>(
      context,
      MaterialPageRoute(
        builder: (context) => ApplyReplacementScreen(
          user: widget.user,
          theme: widget.theme,
          initialSlot: slot,
          initialDay: day,
          initialWeek: fixedWeek,
          userTimetable: _userTimetable,
          existingReplacements: _replacements,
        ),
      ),
    );

    if (newApp != null && mounted) {
      setState(() {
        _replacements = _deduplicateReplacements([newApp, ..._replacements]);
        _view = 'replacement';
      });
    }
  }

  Future<void> _openGeneralApplyModal() async {
    final hasAnySlots = _userTimetable.values.any((list) => list.isNotEmpty);
    if (!hasAnySlots) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('No assigned teaching classes found in your timetable.'),
        ),
      );
      return;
    }

    final newApp = await Navigator.push<ReplacementApplication>(
      context,
      MaterialPageRoute(
        builder: (context) => ApplyReplacementScreen(
          user: widget.user,
          theme: widget.theme,
          initialWeek: _activeWeek,
          userTimetable: _userTimetable,
          existingReplacements: _replacements,
        ),
      ),
    );

    if (newApp != null && mounted) {
      setState(() {
        _replacements = _deduplicateReplacements([newApp, ..._replacements]);
        _view = 'replacement';
      });
    }
  }

  void _openWeekScheduleSlotModal(WeekScheduleSlot slot, String day) {
    if (!widget.user.isStaff) return;
    if (isClassPassed(_activeWeek, day, slot.time)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('Cannot apply replacement for classes that have already passed.'),
        ),
      );
      return;
    }

    if (isClassOngoing(_activeWeek, day, slot.time)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('Cannot apply replacement for classes that are currently ongoing.'),
        ),
      );
      return;
    }

    final pendingRep = _getPendingReplacementForSlot(slot, day, _activeWeek);
    if (pendingRep != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFD97706),
          content: Text('A replacement application (${pendingRep.id}) for this class session is already pending review.'),
        ),
      );
      return;
    }

    final approvedRep = _getApprovedReplacementForSlot(slot, day, _activeWeek);
    if (approvedRep != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF475569),
          content: Text('This class session already has an approved replacement (${approvedRep.id}). It cannot be replaced again.'),
        ),
      );
      return;
    }

    final ts = TimetableSlot(
      slotId: slot.slotId,
      time: slot.time,
      subject: slot.subject,
      room: slot.room,
      lecturer: slot.lecturer,
      type: slot.type,
      color: slot.color,
      classGroup: slot.classGroup,
    );
    _openSlotModal(ts, day);
  }

  void _showExportDialog() {
    final currentSemWeek = getCurrentSemesterWeek(DateTime.now());
    int exportWeek = currentSemWeek;
    String selectedFormat = 'pdf';
    bool isExporting = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final schedule = TimetableExportService.resolveWeekSchedule(
            week: exportWeek,
            userTimetable: _userTimetable,
            replacements: _replacements,
            user: widget.user,
          );

          int repCount = 0;
          int replacedCount = 0;
          for (final d in schedule) {
            for (final s in d.slots) {
              if (s.isReplacement) repCount++;
              if (s.isOriginalReplaced) replacedCount++;
            }
          }

          final weekRange = getWeekDateRange(exportWeek);
          final isCurrent = exportWeek == currentSemWeek;

          return AlertDialog(
            backgroundColor: Colors.white,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFD4C9B4)),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: widget.theme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.download_rounded, color: widget.theme.primary, size: 22),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Export Timetable',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F1F3D),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, size: 20, color: Color(0xFF64748B)),
                ),
              ],
            ),
            contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Subtitle / target week banner (Responsive Column & Wrap to eliminate overflow)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8F5EF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE5DEC9)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'SEMESTER WEEK',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF64748B),
                                  fontFamily: 'monospace',
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFD4C9B4)),
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<int>(
                                    value: exportWeek,
                                    isDense: true,
                                    icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF0F1F3D), size: 18),
                                    items: List.generate(kTotalSemesterWeeks, (idx) {
                                      final w = idx + 1;
                                      return DropdownMenuItem<int>(
                                        value: w,
                                        child: Text(
                                          'Week $w${w == currentSemWeek ? " (Current)" : ""}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: w == exportWeek ? FontWeight.w700 : FontWeight.w500,
                                          ),
                                        ),
                                      );
                                    }),
                                    onChanged: (val) {
                                      if (val != null) {
                                        setModalState(() => exportWeek = val);
                                      }
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text(
                                'Week $exportWeek of $kTotalSemesterWeeks',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F1F3D),
                                ),
                              ),
                              if (isCurrent)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Text(
                                    'Current Week',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Date: $weekRange',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Replacement detection banner
                    if (repCount > 0 || replacedCount > 0) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.star_rounded, size: 20, color: Color(0xFFD97706)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Replacement Class Adjusted for this Week',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF92400E),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    repCount > 0
                                        ? 'Includes $repCount scheduled replacement class session(s) in this week\'s timetable export.'
                                        : 'Includes $replacedCount rescheduled session(s) adjusted in the timetable.',
                                    style: const TextStyle(fontSize: 11, color: Color(0xFF92400E)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.check_circle_outline, size: 16, color: Color(0xFF166534)),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'All classes are regular sessions for this week.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF166534),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Format Selection (Only Calendar File .ics and Printable Schedule .pdf)
                    const Text(
                      'EXPORT FORMAT',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF64748B),
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 8),

                    _buildFormatOption(
                      id: 'pdf',
                      title: 'Printable Schedule (.pdf)',
                      subtitle: 'TAR UMT branded timetable document (can download PDF file)',
                      icon: Icons.picture_as_pdf_rounded,
                      iconColor: const Color(0xFFDC2626),
                      selected: true,
                      onTap: () => setModalState(() => selectedFormat = 'pdf'),
                    ),

                    const SizedBox(height: 18),

                    // Action Buttons
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF64748B),
                              side: const BorderSide(color: Color(0xFFD4C9B4)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: isExporting
                                ? null
                                : () async {
                                    setModalState(() => isExporting = true);
                                    final res = await _executeExport(
                                      week: exportWeek,
                                      format: selectedFormat,
                                      schedule: schedule,
                                    );
                                    setModalState(() => isExporting = false);
                                    if (!context.mounted) return;
                                    Navigator.pop(context);
                                    _showExportResultDialog(
                                      result: res,
                                      week: exportWeek,
                                      format: selectedFormat,
                                    );
                                  },
                            icon: isExporting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.download_rounded, size: 18),
                            label: Text(
                              isExporting ? 'Exporting...' : 'Export & Save File',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: widget.theme.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFormatOption({
    required String id,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF4EFE6) : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? widget.theme.primary : const Color(0xFFE5DEC9),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: const Color(0xFF0F1F3D),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            ),
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? widget.theme.primary : const Color(0xFF94A3B8),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Future<ExportSaveResult> _executeExport({
    required int week,
    required String format,
    required List<WeekDaySchedule> schedule,
  }) async {
    final sanitizedUserId = widget.user.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    String fileName = '';
    String content = '';
    Uint8List? byteData;
    String mimeType = '';
    String typeLabel = '';
    String extension = '';

    if (format == 'ics') {
      fileName = 'Timetable_Week${week}_$sanitizedUserId.ics';
      content = TimetableExportService.generateIcsContent(
        week: week,
        schedule: schedule,
        user: widget.user,
      );
      mimeType = 'text/calendar';
      typeLabel = 'iCalendar files';
      extension = 'ics';
    } else {
      fileName = 'Timetable_Week${week}_$sanitizedUserId.pdf';
      Uint8List? logoBytes;
      try {
        final byteDataAsset = await rootBundle.load('assets/TARUMT.jpg');
        logoBytes = byteDataAsset.buffer.asUint8List();
      } catch (_) {}
      logoBytes ??= getTarumtLogoBytes();

      byteData = TimetableExportService.generatePdfBytes(
        week: week,
        schedule: schedule,
        user: widget.user,
        logoBytes: logoBytes,
      );
      mimeType = 'application/pdf';
      typeLabel = 'PDF documents';
      extension = 'pdf';
    }

    final result = await TimetableExportService.saveExportFile(
      fileName: fileName,
      content: content,
      byteData: byteData,
      mimeType: mimeType,
      typeLabel: typeLabel,
      extension: extension,
    );

    return result;
  }

  Future<void> _showDownloadSuccessPopUp({
    required String fileName,
    Uint8List? byteData,
  }) async {
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (popCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFD4C9B4)),
        ),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF166534).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                color: Color(0xFF166534),
                size: 26,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Download Successful',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F1F3D),
                ),
              ),
            ),
          ],
        ),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F5EF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE5DEC9)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.picture_as_pdf_rounded, color: Color(0xFFDC2626), size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileName,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F1F3D),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'Saved to Downloads folder',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF166534),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Your timetable PDF document has been downloaded and saved successfully to your device. You can open and view it directly or print it anytime.',
              style: TextStyle(fontSize: 12, color: Color(0xFF475569), height: 1.4),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          if (byteData != null)
            ElevatedButton.icon(
              onPressed: () async {
                Navigator.pop(popCtx);
                await openPdfDocument(
                  bytes: byteData,
                  documentUrl: null,
                  fileName: fileName,
                  baseUrl: '',
                );
              },
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Open PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F1F3D),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(popCtx),
            style: TextButton.styleFrom(
              foregroundColor: widget.theme.primary,
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
            ),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showExportResultDialog({
    required ExportSaveResult result,
    required int week,
    required String format,
  }) {
    final isPdf = format == 'pdf';
    final formatTitle = isPdf ? 'Printable Schedule (.pdf)' : 'Calendar File (.ics)';
    final formatIcon = isPdf ? Icons.picture_as_pdf_rounded : Icons.calendar_month_rounded;
    final formatColor = isPdf ? const Color(0xFFDC2626) : const Color(0xFF2563EB);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFD4C9B4)),
        ),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 16, 8),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: (result.success ? const Color(0xFF10B981) : const Color(0xFFDC2626)).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                result.success ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
                color: result.success ? const Color(0xFF10B981) : const Color(0xFFDC2626),
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                result.success
                    ? (isPdf ? 'PDF Downloaded Successfully!' : 'Timetable Exported!')
                    : 'Export Notice',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F1F3D),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 20, color: Color(0xFF64748B)),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F5EF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE5DEC9)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(formatIcon, size: 16, color: formatColor),
                          const SizedBox(width: 6),
                          Text(
                            formatTitle,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: formatColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        result.fileName,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F1F3D),
                        ),
                      ),
                      if (isPdf && result.success) ...[
                        const SizedBox(height: 6),
                        const Row(
                          children: [
                            Icon(Icons.check_circle_rounded, size: 14, color: Color(0xFF166534)),
                            SizedBox(width: 5),
                            Text(
                              'Saved to Downloads folder',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF166534)),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  result.success
                      ? (isPdf
                          ? 'Your official TAR UMT timetable has been downloaded and saved successfully to your device\'s Downloads folder. You can open and view it directly or print it anytime.'
                          : 'The calendar file is ready to import into Google Calendar, Apple Calendar, or Outlook.')
                      : 'Could not save file to device storage (${result.errorMessage}).',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF475569), height: 1.35),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!isPdf) ...[
                      ElevatedButton.icon(
                        onPressed: () async {
                          final bytes = Uint8List.fromList(utf8.encode(result.content));
                          await openPdfDocument(
                            bytes: bytes,
                            documentUrl: null,
                            fileName: result.fileName,
                            baseUrl: '',
                          );
                        },
                        icon: const Icon(Icons.event_available_rounded, size: 16),
                        label: const Text('Add to Calendar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: result.content));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              backgroundColor: Color(0xFF0F1F3D),
                              content: Text('Calendar (.ics) content copied to clipboard!'),
                              duration: Duration(seconds: 3),
                            ),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Copy .ics Data', style: TextStyle(fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0F1F3D),
                          side: const BorderSide(color: Color(0xFFD4C9B4)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ],
                    if (isPdf && result.byteData != null) ...[
                      ElevatedButton.icon(
                        onPressed: () async {
                          final success = await downloadPdfDocument(
                            bytes: result.byteData,
                            documentUrl: null,
                            fileName: result.fileName,
                            baseUrl: '',
                          );
                          if (!mounted || !context.mounted) return;
                          if (success) {
                            await _showDownloadSuccessPopUp(
                              fileName: result.fileName,
                              byteData: result.byteData,
                            );
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: const Color(0xFFDC2626),
                                content: Text('Could not download ${result.fileName}. Please check permissions.'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('Download PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await openPdfDocument(
                            bytes: result.byteData,
                            documentUrl: null,
                            fileName: result.fileName,
                            baseUrl: '',
                          );
                        },
                        icon: const Icon(Icons.picture_as_pdf_rounded, size: 16, color: Color(0xFF0F1F3D)),
                        label: const Text('Open PDF File', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D))),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFFD4C9B4)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          _showInAppTimetablePreview(week: week, result: result);
                        },
                        icon: const Icon(Icons.visibility_rounded, size: 16, color: Color(0xFF0F1F3D)),
                        label: const Text('Preview Schedule', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D))),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFFD4C9B4)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ],
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showInAppTimetablePreview({
    required int week,
    required ExportSaveResult result,
  }) {
    final scheduleDays = TimetableExportService.resolveWeekSchedule(
      week: week,
      userTimetable: _userTimetable,
      replacements: _replacements,
      user: widget.user,
    );
    final weekRange = getWeekDateRange(week);

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFD4C9B4)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820, maxHeight: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Branded Header
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Color(0xFF0F1F3D),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.school_rounded, color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'TAR UMT — OFFICIAL TIMETABLE SCHEDULE',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Week $week ($weekRange) • ${widget.user.name} (${widget.user.id})',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),

              // Timetable Days Content
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: scheduleDays.length,
                  separatorBuilder: (c, i) => const SizedBox(height: 16),
                  itemBuilder: (itemCtx, dIndex) {
                    final daySchedule = scheduleDays[dIndex];
                    return Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8F5EF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE5DEC9)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: const BoxDecoration(
                              color: Color(0xFFEFE8D8),
                              borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${daySchedule.day.toUpperCase()} (${daySchedule.dateStr})',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0F1F3D),
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                Text(
                                  '${daySchedule.slots.length} ${daySchedule.slots.length == 1 ? 'class' : 'classes'}',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          if (daySchedule.slots.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'No classes scheduled for this day.',
                                style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8), fontStyle: FontStyle.italic),
                              ),
                            )
                          else
                            ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              itemCount: daySchedule.slots.length,
                              separatorBuilder: (c, i) => const Divider(height: 1, color: Color(0xFFE5DEC9)),
                              itemBuilder: (c, sIndex) {
                                final slot = daySchedule.slots[sIndex];
                                final isReplaced = slot.isOriginalReplaced;
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: slot.color.withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          slot.time,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: slot.color,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              slot.subject,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: isReplaced ? const Color(0xFF94A3B8) : const Color(0xFF0F1F3D),
                                                decoration: isReplaced ? TextDecoration.lineThrough : null,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${slot.type} • Room: ${slot.room} • Lecturer: ${slot.lecturer}',
                                              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                            ),
                                            if (slot.isReplacement)
                                              Container(
                                                margin: const EdgeInsets.only(top: 4),
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFFEF3C7),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: const Text(
                                                  'Replacement Class Session',
                                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFB45309)),
                                                ),
                                              ),
                                            if (slot.isOnPublicHoliday && slot.holidayName != null)
                                              Container(
                                                margin: const EdgeInsets.only(top: 4),
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFFEE2E2),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  'Public Holiday: ${slot.holidayName}',
                                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              // Action Toolbar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8F5EF),
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(15)),
                  border: Border(top: BorderSide(color: Color(0xFFE5DEC9))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: () async {
                            final success = await downloadPdfDocument(
                              bytes: result.byteData,
                              documentUrl: null,
                              fileName: result.fileName,
                              baseUrl: '',
                            );
                            if (!mounted || !context.mounted) return;
                            if (success) {
                              await _showDownloadSuccessPopUp(
                                fileName: result.fileName,
                                byteData: result.byteData,
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: const Color(0xFFDC2626),
                                  content: Text('Could not download ${result.fileName}. Please check permissions.'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.download_rounded, size: 16),
                          label: const Text('Download PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await openPdfDocument(
                              bytes: result.byteData,
                              documentUrl: null,
                              fileName: result.fileName,
                              baseUrl: '',
                            );
                          },
                          icon: const Icon(Icons.open_in_new_rounded, size: 16, color: Color(0xFF0F1F3D)),
                          label: const Text('Open in PDF App', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D))),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFD4C9B4)),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingTimetable) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 80),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(widget.theme.primary),
              ),
              const SizedBox(height: 16),
              Text(
                'Loading enrolled timetable for ${widget.user.name}...',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isStaff = widget.user.isStaff;
    final activeWeekSchedule = TimetableExportService.resolveWeekSchedule(
      week: _activeWeek,
      userTimetable: _userTimetable,
      replacements: _replacements,
      user: widget.user,
    );
    final activeDaySchedule = activeWeekSchedule.firstWhere(
      (d) => d.day == _activeDay,
      orElse: () => WeekDaySchedule(
        day: _activeDay,
        date: DateTime.now(),
        dateStr: '',
        slots: const [],
      ),
    );
    final dailySlots = activeDaySchedule.slots;
    final isViewingToday =
        _activeWeek == getCurrentSemesterWeek(DateTime.now()) &&
            _activeDay == getCurrentDayName(DateTime.now());

    return RefreshIndicator(
      onRefresh: _fetchTimetable,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'SHORT SEMESTER 2026 (7 WEEKS)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF94A3B8),
                            letterSpacing: 1,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Timetable',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F1F3D),
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '2 Nov 2026 - 20 Dec 2026 (7 Weeks)  ·  ${widget.user.faculty}  -  ${widget.user.isStudent ? "Year 2, ${widget.user.id}" : "Staff, ${widget.user.id}"}',
                          style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _showExportDialog,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text(
                      'Export',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: widget.theme.primary,
                      foregroundColor: Colors.white,
                      elevation: 1,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // View Switcher (Daily / Weekly Grid / Replacement)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDE6D6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildViewTab(id: 'daily', label: 'Daily'),
                      const SizedBox(width: 4),
                      _buildViewTab(id: 'weekly', label: 'Weekly Grid'),
                      if (isStaff) ...[
                        const SizedBox(width: 4),
                        _buildViewTab(
                          id: 'replacement',
                          label: 'Replacement Application',
                        ),
                      ],
                      if (!isStaff) ...[
                        const SizedBox(width: 4),
                        _buildViewTab(
                          id: 'leave',
                          label: 'Leave Application',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // --- REPLACEMENT APPLICATION VIEW -------------------------
              if (_view == 'replacement' && isStaff) ...[
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 420;
                    return isNarrow
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'Replacement Applications',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F1F3D),
                                ),
                              ),
                              const SizedBox(height: 10),
                              ElevatedButton.icon(
                                onPressed: _openGeneralApplyModal,
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Apply Replacement'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: widget.theme.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Expanded(
                                child: Text(
                                  'Replacement Applications',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F1F3D),
                                  ),
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: _openGeneralApplyModal,
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Apply Replacement'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: widget.theme.primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ],
                          );
                  },
                ),
                const SizedBox(height: 14),

                // Status Filter Tabs (Pending, Approved, Rejected, Cancelled, All)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['All', 'Pending', 'Approved', 'Rejected', 'Cancelled'].map((statusTab) {
                      final isSelected = _replacementFilterStatus == statusTab;
                      final count = _getStatusCount(statusTab);

                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InkWell(
                          onTap: () => setState(() => _replacementFilterStatus = statusTab),
                          borderRadius: BorderRadius.circular(20),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSelected ? widget.theme.sidebarBg : Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isSelected ? widget.theme.sidebarBg : const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  statusTab,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                                    color: isSelected ? Colors.white : const Color(0xFF475569),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? Colors.white.withValues(alpha: 0.25)
                                        : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '$count',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isSelected ? Colors.white : const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 14),

                if (_displayedReplacements.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.assignment_outlined, size: 44, color: widget.theme.primary.withValues(alpha: 0.5)),
                        const SizedBox(height: 12),
                        Text(
                          _replacementFilterStatus == 'All'
                              ? 'No Replacement Applications Yet'
                              : 'No $_replacementFilterStatus Applications',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _replacementFilterStatus == 'All'
                              ? 'Tap "Apply Replacement" above or tap any upcoming class in your daily schedule to submit a replacement application.'
                              : 'There are currently no replacement applications with "$_replacementFilterStatus" status.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  )
                else
                  ..._displayedReplacements.map((rep) {
                    final isCancelled = rep.status.toLowerCase().contains('cancel');
                    final isRejected = !isCancelled && rep.status.toLowerCase().contains('rejected');
                    final isApproved = !isCancelled && !isRejected && (rep.status.toLowerCase() == 'approved' || (rep.status.toLowerCase().contains('approved') && !rep.status.toLowerCase().contains('pending')));
                    final isPending = !isCancelled && !isRejected && !isApproved;

                    final statusColor = isCancelled
                        ? const Color(0xFF475569)
                        : (isApproved
                            ? const Color(0xFF065F46)
                            : (isRejected
                                ? const Color(0xFF991B1B)
                                : const Color(0xFF92400E)));
                    final statusBg = isCancelled
                        ? const Color(0xFFE2E8F0)
                        : (isApproved
                            ? const Color(0xFFD1FAE5)
                            : (isRejected
                                ? const Color(0xFFFEE2E2)
                                : const Color(0xFFFEF3C7)));
                    final statusBorder = isCancelled
                        ? const Color(0xFFCBD5E1)
                        : (isApproved
                            ? const Color(0xFFA7F3D0)
                            : (isRejected
                                ? const Color(0xFFFECACA)
                                : const Color(0xFFFDE68A)));

                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      color: isCancelled ? const Color(0xFFF1F5F9) : Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isCancelled ? const Color(0xFFCBD5E1) : const Color(0xFFD4C9B4),
                          width: isCancelled ? 1.2 : 1.0,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${rep.id}  ·  ${rep.course}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: isCancelled ? const Color(0xFF475569) : const Color(0xFF0F1F3D),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusBg,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: statusBorder,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isPending) ...[
                                        const Icon(Icons.hourglass_top_rounded, size: 12, color: Color(0xFF92400E)),
                                        const SizedBox(width: 4),
                                      ] else if (isCancelled) ...[
                                        const Icon(Icons.cancel_outlined, size: 12, color: Color(0xFF475569)),
                                        const SizedBox(width: 4),
                                      ],
                                      Text(
                                        isCancelled
                                            ? 'Cancelled'
                                            : (isPending ? 'Pending' : rep.status),
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: statusColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${rep.classType} (${rep.group})',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                                if (rep.updatedAt != null && rep.updatedAt!.trim().isNotEmpty) ...[
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.update_rounded, size: 12, color: Color(0xFF64748B)),
                                      const SizedBox(width: 3),
                                      Text(
                                        'Updated: ${rep.updatedAt}',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w500,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ] else if (rep.createdAt != null && rep.createdAt!.trim().isNotEmpty) ...[
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.access_time_rounded, size: 12, color: Color(0xFF94A3B8)),
                                      const SizedBox(width: 3),
                                      Text(
                                        'Created: ${rep.createdAt}',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w500,
                                          color: Color(0xFF94A3B8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                            if (isPending) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(color: const Color(0xFFFDE68A)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.schedule_rounded, size: 12, color: Color(0xFFB45309)),
                                    SizedBox(width: 5),
                                    Text(
                                      'Waiting for admin review & action',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFFB45309),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (isCancelled) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(color: const Color(0xFFCBD5E1)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.block_rounded, size: 12, color: Color(0xFF475569)),
                                    SizedBox(width: 5),
                                    Text(
                                      'This replacement request was cancelled',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            Divider(
                              height: 18,
                              color: isCancelled ? const Color(0xFFCBD5E1) : const Color(0xFFF0EBE1),
                            ),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Original Session',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF94A3B8),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Builder(
                                        builder: (context) {
                                          final origVenue = _getOriginalVenue(rep);
                                          final origTimeStr = rep.origTime.isNotEmpty
                                              ? 'Time: ${TimetableExportService.formatClassTimeRange(rep.origTime)}'
                                              : '';
                                          final origVenueStr = origVenue.isNotEmpty ? 'Venue: $origVenue' : '';
                                          final details = [
                                            if (rep.origWeek != null && rep.origWeek!.isNotEmpty) rep.origWeek!,
                                            if (rep.origDate.isNotEmpty) rep.origDate,
                                            if (origTimeStr.isNotEmpty) origTimeStr,
                                            if (origVenueStr.isNotEmpty) origVenueStr,
                                          ].join('\n');

                                          return Text(
                                            details,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF475569),
                                              height: 1.35,
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Proposed Replacement',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF94A3B8),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'Date: ${rep.replacementDate}\nTime: ${TimetableExportService.formatClassTimeRange(rep.replacementTime)}\nVenue: ${rep.venue}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: isCancelled ? const Color(0xFF64748B) : const Color(0xFF0F1F3D),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: isCancelled ? const Color(0xFFE2E8F0).withValues(alpha: 0.5) : const Color(0xFFFAF8F5),
                                borderRadius: BorderRadius.circular(8),
                                border: isCancelled ? Border.all(color: const Color(0xFFCBD5E1)) : null,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Reason: ${rep.reason}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                  if (rep.fileName != null && _isLikelyFileName(rep.fileName)) ...[
                                    const SizedBox(height: 8),
                                    if (_isImageFile(rep.fileName)) ...[
                                      // --- Inline Image Preview for Replacement Card ---
                                      InkWell(
                                        onTap: () => _viewSupportingDocument(rep),
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF8FAFC),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: const Color(0xFFCBD5E1)),
                                          ),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.stretch,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                decoration: const BoxDecoration(
                                                  color: Color(0xFFEFF6FF),
                                                  borderRadius: BorderRadius.vertical(top: Radius.circular(7)),
                                                ),
                                                child: Row(
                                                  children: [
                                                    const Icon(Icons.image_rounded, size: 14, color: Color(0xFF2563EB)),
                                                    const SizedBox(width: 6),
                                                    Expanded(
                                                      child: Text(
                                                        rep.fileName!,
                                                        style: const TextStyle(
                                                          fontSize: 11,
                                                          fontWeight: FontWeight.w700,
                                                          color: Color(0xFF1D4ED8),
                                                        ),
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    const Text(
                                                      'Tap to zoom',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color: Color(0xFF2563EB),
                                                        fontWeight: FontWeight.w600,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              ClipRRect(
                                                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(7)),
                                                child: SizedBox(
                                                  height: 140,
                                                  width: double.infinity,
                                                  child: _buildImageWidget(
                                                    rep,
                                                    height: 140,
                                                    fit: BoxFit.cover,
                                                    isThumbnail: true,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ] else if (rep.fileName!.toLowerCase().endsWith('.pdf')) ...[
                                      // --- Rich PDF Review Card directly on Replacement Card ---
                                      Container(
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFF1F2),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: const Color(0xFFFECDD3)),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            // Top Header Bar
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                              decoration: const BoxDecoration(
                                                color: Color(0xFFFEE2E2),
                                                borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
                                              ),
                                              child: Row(
                                                children: [
                                                  const Icon(Icons.picture_as_pdf_rounded, size: 16, color: Color(0xFFDC2626)),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    child: Text(
                                                      rep.fileName!,
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w700,
                                                        color: Color(0xFF991B1B),
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            // PDF Content & Actions
                                            Padding(
                                              padding: const EdgeInsets.all(10),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Container(
                                                        padding: const EdgeInsets.all(8),
                                                        decoration: BoxDecoration(
                                                          color: Colors.white,
                                                          borderRadius: BorderRadius.circular(6),
                                                          border: Border.all(color: const Color(0xFFFECDD3)),
                                                        ),
                                                        child: const Icon(Icons.description_rounded, size: 24, color: Color(0xFFDC2626)),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Expanded(
                                                        child: Column(
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          children: [
                                                            Text(
                                                              rep.fileName!,
                                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F1F3D)),
                                                              maxLines: 1,
                                                              overflow: TextOverflow.ellipsis,
                                                            ),
                                                            const SizedBox(height: 2),
                                                            Text(
                                                              'PDF Document  ·  ${_getPdfSize(rep)}',
                                                              style: const TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                                                            ),
                                                            const SizedBox(height: 2),
                                                            const Text(
                                                              'Table: replacement_class_requests (document_data)',
                                                              style: TextStyle(fontSize: 9, color: Color(0xFF94A3B8), fontFamily: 'monospace'),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 10),
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: ElevatedButton.icon(
                                                          onPressed: () => _openReplacementDocument(rep),
                                                          icon: const Icon(Icons.picture_as_pdf_rounded, size: 13),
                                                          label: const Text('Review PDF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                                          style: ElevatedButton.styleFrom(
                                                            backgroundColor: const Color(0xFFDC2626),
                                                            foregroundColor: Colors.white,
                                                            padding: const EdgeInsets.symmetric(vertical: 8),
                                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Expanded(
                                                        child: OutlinedButton.icon(
                                                          onPressed: () => _downloadReplacementDocument(rep),
                                                          icon: const Icon(Icons.download_rounded, size: 13, color: Color(0xFF991B1B)),
                                                          label: const Text('Download', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF991B1B))),
                                                          style: OutlinedButton.styleFrom(
                                                            side: const BorderSide(color: Color(0xFFFECDD3)),
                                                            backgroundColor: Colors.white,
                                                            padding: const EdgeInsets.symmetric(vertical: 8),
                                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      InkWell(
                                                        onTap: () => _viewSupportingDocument(rep),
                                                        borderRadius: BorderRadius.circular(6),
                                                        child: Container(
                                                          padding: const EdgeInsets.all(7),
                                                          decoration: BoxDecoration(
                                                            color: Colors.white,
                                                            borderRadius: BorderRadius.circular(6),
                                                            border: Border.all(color: const Color(0xFFFECDD3)),
                                                          ),
                                                          child: const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFF991B1B)),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ] else ...[
                                      // --- Non-Image (Other Docs) Chip ---
                                      InkWell(
                                        onTap: () => _viewSupportingDocument(rep),
                                        borderRadius: BorderRadius.circular(6),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEFF6FF),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: const Color(0xFFBFDBFE)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.attach_file_rounded, size: 15, color: Color(0xFF2563EB)),
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  rep.fileName!,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF1D4ED8),
                                                    decoration: TextDecoration.underline,
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              const Icon(Icons.visibility_outlined, size: 14, color: Color(0xFF2563EB)),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ],
                              ),
                            ),
                            if (isPending) ...[
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerRight,
                                child: OutlinedButton.icon(
                                  onPressed: () => _confirmCancelApplication(rep),
                                  icon: const Icon(Icons.cancel_outlined, size: 14, color: Color(0xFFDC2626)),
                                  label: const Text(
                                    'Cancel Application',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFFDC2626),
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                                    foregroundColor: const Color(0xFFDC2626),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
              ],

              // --- LEAVE APPLICATION VIEW (STUDENT) ----------------------
              if (_view == 'leave' && !isStaff) ...[
                _buildLeaveApplicationView(),
              ],

              // --- DAILY VIEW ------------------------------------------
              if (_view == 'daily') ...[
                // --- 7-Week Horizontal Selector -------------------------
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: kTotalSemesterWeeks,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final week = idx + 1;
                      final isSelected = _activeWeek == week;

                      return ElevatedButton(
                        onPressed: () => setState(() => _activeWeek = week),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isSelected
                              ? widget.theme.primary
                              : Colors.white,
                          foregroundColor: isSelected
                              ? Colors.white
                              : const Color(0xFF0F1F3D),
                          elevation: isSelected ? 2 : 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: BorderSide(
                              color: isSelected
                                  ? widget.theme.primary
                                  : const Color(0xFFD4C9B4),
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        child: Text(
                          'Week $week',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                // Day Selector Tabs (Mon - Sun)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDE6D6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: kWeekDays.map((d) {
                      final isSelected = _activeDay == d;
                      final isToday = _activeWeek == getCurrentSemesterWeek(DateTime.now()) &&
                          d == getCurrentDayName(DateTime.now());

                      return Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _activeDay = d),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? widget.theme.sidebarBg
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  d.substring(0, 3),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: isSelected
                                        ? const Color(0xFFF5F0E8)
                                        : (isToday
                                            ? widget.theme.primary
                                            : const Color(0xFF64748B)),
                                  ),
                                ),
                                if (isToday) ...[
                                  const SizedBox(height: 2),
                                  Container(
                                    width: 4,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? const Color(0xFFF5F0E8)
                                          : widget.theme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 16),

                // Date Label & Week Indicator (e.g. Saturday (7/11/2026) [Today] | Week 1 of 7)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              '$_activeDay (${getSpecificDate(_activeWeek, _activeDay)})',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F1F3D),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isViewingToday) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Text(
                                'Today',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Text(
                      'Week $_activeWeek of $kTotalSemesterWeeks',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF64748B),
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Daily Slots
                if (dailySlots.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.event_busy_outlined,
                          size: 40,
                          color: Color(0xFF94A3B8),
                        ),
                        SizedBox(height: 10),
                        Text(
                          'No classes scheduled today',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF475569),
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  )
                else
                  Column(
                    children: dailySlots.map((slot) {
                      final isPassed = isClassPassed(_activeWeek, _activeDay, slot.time);
                      final isOngoing = isClassOngoing(_activeWeek, _activeDay, slot.time);
                      final isClickable = isStaff && !slot.isReplacement && !isPassed && !isOngoing;
                      final typeColor = isPassed
                          ? const Color(0xFF94A3B8)
                          : (slot.isReplacement
                              ? const Color(0xFFD97706)
                              : (slot.isOriginalReplaced
                                  ? const Color(0xFF94A3B8)
                                  : TimetableSlot.getColorForType(slot.type)));

                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        color: isPassed
                            ? const Color(0xFFF8FAFC)
                            : (slot.isReplacement
                                ? const Color(0xFFFFFDF5)
                                : (slot.isOriginalReplaced ? const Color(0xFFFAFAFA) : Colors.white)),
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: isPassed
                                ? const Color(0xFFE2E8F0)
                                : (slot.isReplacement
                                    ? const Color(0xFFFDE68A)
                                    : (slot.isOriginalReplaced ? const Color(0xFFE2E8F0) : const Color(0xFFD4C9B4))),
                          ),
                        ),
                        child: InkWell(
                          onTap: isClickable
                              ? () => _openWeekScheduleSlotModal(slot, _activeDay)
                              : null,
                          child: Stack(
                            children: [
                              Positioned(
                                left: 0,
                                top: 0,
                                bottom: 0,
                                width: 5,
                                child: Container(color: typeColor),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: 115,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            TimetableExportService.formatClassTimeRange(slot.time),
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: isPassed ? const Color(0xFF64748B) : const Color(0xFF0F1F3D),
                                              fontFamily: 'monospace',
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          if (slot.isReplacement) ...[
                                            Wrap(
                                              spacing: 4,
                                              runSpacing: 3,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: TimetableSlot.getColorForType(slot.type),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    slot.type.toUpperCase(),
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w700,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFD97706),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: const Text(
                                                    'REPLACEMENT',
                                                    style: TextStyle(
                                                      fontSize: 9,
                                                      fontWeight: FontWeight.w700,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ),
                                                if (isPassed)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0xFF64748B),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: const Text(
                                                      'ENDED',
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        fontWeight: FontWeight.w700,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  )
                                                 else if (isOngoing)
                                                   Container(
                                                     padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                     decoration: BoxDecoration(
                                                       color: const Color(0xFF16A34A),
                                                       borderRadius: BorderRadius.circular(4),
                                                     ),
                                                     child: const Text(
                                                       'ONGOING',
                                                       style: TextStyle(
                                                         fontSize: 9,
                                                         fontWeight: FontWeight.w700,
                                                         color: Colors.white,
                                                       ),
                                                     ),
                                                   ),
                                              ],
                                            ),
                                          ] else ...[
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: typeColor,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                isPassed
                                                    ? 'ENDED'
                                                    : (isOngoing ? 'ONGOING' : (slot.isOriginalReplaced ? 'MOVED' : slot.type)),
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            slot.subject,
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                              color: (isPassed || slot.isOriginalReplaced)
                                                  ? const Color(0xFF94A3B8)
                                                  : const Color(0xFF0F1F3D),
                                              decoration: slot.isOriginalReplaced ? TextDecoration.lineThrough : null,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          if (isPassed && isStaff && !slot.isReplacement) ...[
                                            Container(
                                              margin: const EdgeInsets.only(top: 3),
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF1F5F9),
                                                borderRadius: BorderRadius.circular(4),
                                                border: Border.all(color: const Color(0xFFE2E8F0)),
                                              ),
                                              child: const Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(Icons.lock_clock_outlined, size: 12, color: Color(0xFF64748B)),
                                                  SizedBox(width: 4),
                                                  Text(
                                                    'Class ended  ·  Non-replaceable',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w600,
                                                      color: Color(0xFF64748B),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                           ] else if (isOngoing && isStaff && !slot.isReplacement) ...[
                                             Container(
                                               margin: const EdgeInsets.only(top: 3),
                                               padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                               decoration: BoxDecoration(
                                                 color: const Color(0xFFFEF3C7),
                                                 borderRadius: BorderRadius.circular(4),
                                                 border: Border.all(color: const Color(0xFFFDE68A)),
                                               ),
                                               child: const Row(
                                                 mainAxisSize: MainAxisSize.min,
                                                 children: [
                                                   Icon(Icons.access_time_filled, size: 12, color: Color(0xFFB45309)),
                                                   SizedBox(width: 4),
                                                   Text(
                                                     'Class ongoing  ·  Non-replaceable',
                                                     style: TextStyle(
                                                       fontSize: 10,
                                                       fontWeight: FontWeight.w600,
                                                       color: Color(0xFFB45309),
                                                     ),
                                                   ),
                                                 ],
                                               ),
                                             ),
                                             const SizedBox(height: 3),
                                          ] else if (isClickable) ...[
                                            Container(
                                              margin: const EdgeInsets.only(top: 3),
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: widget.theme.primary.withValues(alpha: 0.08),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(Icons.touch_app_outlined, size: 12, color: widget.theme.primary),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    'Tap to apply replacement',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w600,
                                                      color: widget.theme.primary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                          ],
                                          if (slot.isReplacement) ...[
                                            Text(
                                              slot.lecturer,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF64748B),
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                            if (slot.replacementNote != null) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                slot.replacementNote!,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFF92400E),
                                                ),
                                              ),
                                            ],
                                          ] else if (slot.isOriginalReplaced && slot.replacementNote != null) ...[
                                            Text(
                                              slot.replacementNote!,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFFB91C1C),
                                              ),
                                            ),
                                          ] else if (isStaff) ...[
                                            Text(
                                              'Class: ${slot.classGroup ?? "RCS2-G1"}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF64748B),
                                              ),
                                            ),
                                            Text(
                                              'Venue: ${slot.room}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF64748B),
                                              ),
                                            ),
                                          ] else ...[
                                            Text(
                                              slot.lecturer,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF64748B),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (!isStaff || slot.isReplacement) ...[
                                      const SizedBox(width: 8),
                                      Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          const Text(
                                            'Room',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFF94A3B8),
                                            ),
                                          ),
                                          Text(
                                            slot.room,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF0F1F3D),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                ),

                const SizedBox(height: 24),
              ],

              // --- WEEKLY GRID VIEW ------------------------------------
              if (_view == 'weekly') ...[
                // Week Selector Quick Bar
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: kTotalSemesterWeeks,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, idx) {
                      final week = idx + 1;
                      final isSelected = _activeWeek == week;
                      return OutlinedButton(
                        onPressed: () => setState(() => _activeWeek = week),
                        style: OutlinedButton.styleFrom(
                          backgroundColor:
                              isSelected ? widget.theme.primary : Colors.white,
                          foregroundColor: isSelected
                              ? Colors.white
                              : const Color(0xFF0F1F3D),
                          side: BorderSide(
                            color: isSelected
                                ? widget.theme.primary
                                : const Color(0xFFD4C9B4),
                            width: isSelected ? 2 : 1,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        child: Text(
                          'Week $week',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'monospace',
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),

                ...kWeekDays.map((day) {
                  final daySchedule = activeWeekSchedule.firstWhere(
                    (d) => d.day == day,
                    orElse: () => WeekDaySchedule(
                      day: day,
                      date: DateTime.now(),
                      dateStr: '',
                      slots: const [],
                    ),
                  );
                  final daySlots = daySchedule.slots;
                  final dayDate = daySchedule.dateStr;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFD4C9B4)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          color: widget.theme.sidebarBg,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                day,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFF5F0E8),
                                ),
                              ),
                              Text(
                                dayDate,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: const Color(0xFFF5F0E8).withValues(alpha: 0.75),
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: daySlots.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                    child: Text(
                                      'No classes scheduled',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontStyle: FontStyle.italic,
                                        color: Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ),
                                )
                              : Column(
                                  children: daySlots.map((slot) {
                                  final isPassed = isClassPassed(_activeWeek, day, slot.time);
                                  final isOngoing = isClassOngoing(_activeWeek, day, slot.time);
                                  final isClickable = isStaff && !slot.isReplacement && !isPassed && !isOngoing;
                                  final typeColor = isPassed
                                      ? const Color(0xFF94A3B8)
                                      : (slot.isReplacement
                                          ? const Color(0xFFD97706)
                                          : (slot.isOriginalReplaced
                                              ? const Color(0xFF94A3B8)
                                              : TimetableSlot.getColorForType(slot.type)));

                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    decoration: BoxDecoration(
                                      color: isPassed
                                          ? const Color(0xFFF1F5F9)
                                          : (slot.isReplacement
                                              ? const Color(0xFFFFFDF5)
                                              : (slot.isOriginalReplaced ? const Color(0xFFF9F9F9) : const Color(0xFFF8F5EF))),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: isPassed
                                            ? const Color(0xFFE2E8F0)
                                            : (slot.isReplacement
                                                ? const Color(0xFFFDE68A)
                                                : (slot.isOriginalReplaced ? const Color(0xFFE2E8F0) : const Color(0xFFE5DEC9))),
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: isClickable
                                          ? () => _openWeekScheduleSlotModal(slot, day)
                                          : null,
                                      child: Stack(
                                        children: [
                                          Positioned(
                                            left: 0,
                                            top: 0,
                                            bottom: 0,
                                            width: 4,
                                            child: Container(color: typeColor),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                                            child: Row(
                                              crossAxisAlignment: CrossAxisAlignment.center,
                                              children: [
                                                SizedBox(
                                                  width: 96,
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment.start,
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        TimetableExportService.formatClassTimeRange(slot.time),
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: isPassed
                                                              ? const Color(0xFF64748B)
                                                              : const Color(0xFF0F1F3D),
                                                          fontFamily:
                                                              'monospace',
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      if (slot.isReplacement) ...[
                                                        Wrap(
                                                          spacing: 3,
                                                          runSpacing: 2,
                                                          children: [
                                                            Container(
                                                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                                              decoration: BoxDecoration(
                                                                color: TimetableSlot.getColorForType(slot.type),
                                                                borderRadius: BorderRadius.circular(3),
                                                              ),
                                                              child: Text(
                                                                slot.type.length >= 3 ? slot.type.substring(0, 3).toUpperCase() : slot.type.toUpperCase(),
                                                                style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w700, color: Colors.white),
                                                              ),
                                                            ),
                                                            Container(
                                                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                                              decoration: BoxDecoration(
                                                                color: const Color(0xFFD97706),
                                                                borderRadius: BorderRadius.circular(3),
                                                              ),
                                                              child: const Text(
                                                                'REP',
                                                                style: TextStyle(fontSize: 8, fontWeight: FontWeight.w700, color: Colors.white),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ] else ...[
                                                        Container(
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            horizontal: 5,
                                                            vertical: 1,
                                                          ),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: typeColor,
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(3),
                                                          ),
                                                          child: Text(
                                                            isPassed
                                                                ? 'ENDED'
                                                                : (isOngoing ? 'ONGOING' : (slot.isOriginalReplaced ? 'MOVED' : slot.type)),
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 9,
                                                              fontWeight:
                                                                  FontWeight.w700,
                                                              color: Colors.white,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        slot.subject,
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: (isPassed || slot.isOriginalReplaced)
                                                              ? const Color(0xFF94A3B8)
                                                              : const Color(0xFF0F1F3D),
                                                          decoration: slot.isOriginalReplaced ? TextDecoration.lineThrough : null,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      if (slot.isReplacement) ...[
                                                        Text(
                                                          slot.lecturer,
                                                          style: const TextStyle(
                                                            fontSize: 11,
                                                            color: Color(0xFF64748B),
                                                            fontWeight: FontWeight.w500,
                                                          ),
                                                        ),
                                                        if (slot.replacementNote != null) ...[
                                                          const SizedBox(height: 2),
                                                          Text(
                                                            slot.replacementNote!,
                                                            style: const TextStyle(
                                                              fontSize: 10,
                                                              fontWeight: FontWeight.w600,
                                                              color: Color(0xFF92400E),
                                                            ),
                                                          ),
                                                        ],
                                                      ] else if (slot.isOriginalReplaced && slot.replacementNote != null) ...[
                                                        Text(
                                                          slot.replacementNote!,
                                                          style: const TextStyle(
                                                            fontSize: 10,
                                                            fontWeight: FontWeight.w600,
                                                            color: Color(0xFFB91C1C),
                                                          ),
                                                        ),
                                                      ] else ...[
                                                        Text(
                                                          isStaff
                                                              ? (isPassed
                                                                  ? 'Class ended  ·  Group: ${slot.classGroup ?? "RCS2-G1"}'
                                                                  : (isOngoing ? 'Class ongoing  ·  Non-replaceable' : 'Group: ${slot.classGroup ?? "RCS2-G1"}  ·  Tap to replace'))
                                                              : slot.lecturer,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color: isStaff && !isPassed && !isOngoing
                                                                ? widget.theme.primary
                                                                : (isOngoing ? const Color(0xFFB45309) : const Color(0xFF64748B)),
                                                            fontWeight: isStaff && !isPassed
                                                                ? FontWeight.w600
                                                                : FontWeight.normal,
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  constraints: const BoxConstraints(maxWidth: 85),
                                                  child: Text(
                                                    'Room: ${slot.room}',
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w600,
                                                      color: Color(0xFF0F1F3D),
                                                    ),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

  Widget _buildViewTab({required String id, required String label}) {
    final isSelected = _view == id;
    return GestureDetector(
      onTap: () => setState(() => _view = id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? widget.theme.sidebarBg : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isSelected ? const Color(0xFFF5F0E8) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // STUDENT LEAVE APPLICATION HELPERS & VIEWS
  // ===========================================================================

  Future<void> _viewLeaveSupportingDocument(LeaveApplication leave) async {
    final fileName = leave.supportingDocument ?? 'Document';
    final isImage = _isImageFile(fileName);
    final isPdf = fileName.toLowerCase().trim().endsWith('.pdf');

    String? rawData = (leave.documentData != null && leave.documentData!.trim().isNotEmpty)
        ? leave.documentData!.trim()
        : _leaveDocumentDataCache[leave.id];

    bool isFetching = (rawData == null || rawData.isEmpty) && leave.id.isNotEmpty;
    Uint8List? docBytes = _decodeBase64Bytes(rawData);

    await showDialog(
      context: context,
      builder: (ctx) {
        bool startedFetch = false;
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            if (isFetching && !startedFetch) {
              startedFetch = true;
              ApiService.getLeaveApplicationDetail(applicationId: leave.id).then((detail) {
                final fetched = detail?['document_data']?.toString().trim();
                if (fetched != null && fetched.isNotEmpty) {
                  _leaveDocumentDataCache[leave.id] = fetched;
                  rawData = fetched;
                  docBytes = _decodeBase64Bytes(fetched);
                }
                if (dialogCtx.mounted) {
                  setDialogState(() {
                    isFetching = false;
                  });
                }
              }).catchError((_) {
                if (dialogCtx.mounted) {
                  setDialogState(() {
                    isFetching = false;
                  });
                }
              });
            }

            final hasBytes = docBytes != null && docBytes!.isNotEmpty;
            String fileSizeLabel = '';
            if (hasBytes) {
              final len = docBytes!.length;
              fileSizeLabel = len > 1024 * 1024
                  ? '${(len / (1024 * 1024)).toStringAsFixed(2)} MB'
                  : '${(len / 1024).toStringAsFixed(1)} KB';
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              title: Row(
                children: [
                  Icon(
                    isPdf
                        ? Icons.picture_as_pdf_rounded
                        : (isImage ? Icons.image_rounded : Icons.description_rounded),
                    color: isPdf ? const Color(0xFFDC2626) : const Color(0xFF2563EB),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      fileName,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 500,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isFetching)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 36),
                          child: Column(
                            children: [
                              CircularProgressIndicator(),
                              SizedBox(height: 12),
                              Text(
                                'Loading document from server...',
                                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        )
                      else if (isImage && hasBytes) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            color: const Color(0xFFF1F5F9),
                            constraints: const BoxConstraints(maxHeight: 340),
                            child: InteractiveViewer(
                              minScale: 1.0,
                              maxScale: 4.0,
                              child: Image.memory(
                                docBytes!,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () async {
                                  final ok = await openPdfDocument(
                                    bytes: docBytes,
                                    documentUrl: null,
                                    fileName: fileName,
                                    baseUrl: ApiService.baseUrl,
                                  );
                                  if (!ok && mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        backgroundColor: const Color(0xFFDC2626),
                                        content: Text('Unable to open $fileName externally.'),
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                                label: const Text('Open Image', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF2563EB),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final ok = await downloadPdfDocument(
                                    bytes: docBytes,
                                    documentUrl: null,
                                    fileName: fileName,
                                    baseUrl: ApiService.baseUrl,
                                  );
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        backgroundColor: ok ? const Color(0xFF166534) : const Color(0xFFDC2626),
                                        content: Text(ok ? 'Saved $fileName to Downloads.' : 'Failed to download $fileName.'),
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.download_rounded, size: 15),
                                label: const Text('Download', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else if (hasBytes) ...[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isPdf ? const Color(0xFFFEF2F2) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isPdf ? const Color(0xFFFECDD3) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                isPdf ? Icons.picture_as_pdf_rounded : Icons.file_present_rounded,
                                size: 48,
                                color: isPdf ? const Color(0xFFDC2626) : const Color(0xFF2563EB),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                fileName,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Color(0xFF0F1F3D)),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${isPdf ? "Adobe PDF Document" : "Attached Document"}  ·  $fileSizeLabel',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      onPressed: () async {
                                        final ok = await openPdfDocument(
                                          bytes: docBytes,
                                          documentUrl: null,
                                          fileName: fileName,
                                          baseUrl: ApiService.baseUrl,
                                        );
                                        if (!ok && mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              backgroundColor: const Color(0xFFDC2626),
                                              content: Text('Unable to open $fileName. Try downloading it instead.'),
                                            ),
                                          );
                                        }
                                      },
                                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                                      label: Text(
                                        isPdf ? 'Open PDF' : 'Open File',
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: isPdf ? const Color(0xFFDC2626) : const Color(0xFF2563EB),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(vertical: 10),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () async {
                                        final ok = await downloadPdfDocument(
                                          bytes: docBytes,
                                          documentUrl: null,
                                          fileName: fileName,
                                          baseUrl: ApiService.baseUrl,
                                        );
                                        if (mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              backgroundColor: ok ? const Color(0xFF166534) : const Color(0xFFDC2626),
                                              content: Text(ok ? 'Saved $fileName to Downloads.' : 'Failed to download $fileName.'),
                                            ),
                                          );
                                        }
                                      },
                                      icon: const Icon(Icons.download_rounded, size: 15),
                                      label: const Text('Download', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(vertical: 10),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            children: [
                              const Icon(Icons.broken_image_outlined, size: 48, color: Color(0xFF94A3B8)),
                              const SizedBox(height: 10),
                              Text(
                                fileName,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'No file content was stored in the database for this older record.',
                                style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _confirmCancelLeaveApplication(LeaveApplication leave) async {
    final shouldCancel = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Cancel Leave Application?'),
        content: Text(
          'Are you sure you want to cancel your leave application for ${leave.dateRangeDisplay}?\n\n'
          'The application will be removed from pending review.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Application'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Yes, Cancel'),
          ),
        ],
      ),
    );

    if (shouldCancel == true) {
      try {
        await FirebaseRealtimeService.cancelLeaveApplication(
          applicationId: leave.id,
          studentId: widget.user.id,
        );
        await _fetchLeaveApplications();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF0F1F3D),
              content: Text('Leave application ${leave.id} has been cancelled.'),
            ),
          );
        }
      } catch (e) {
        debugPrint('Error cancelling leave: $e');
      }
    }
  }

  Future<void> _openApplyLeaveModal() async {
    FocusScope.of(context).unfocus();
    DateTime startDate = DateTime.now();
    DateTime endDate = DateTime.now();
    bool isSingleDay = true;
    String reasonCategory = 'Medical / Sick Leave (MC)';
    final reasonController = TextEditingController();
    final reasonFocusNode = FocusNode();
    String? attachedFileName;
    String? attachedFileBase64;
    bool isSubmitting = false;

    final categories = [
      'Medical / Sick Leave (MC)',
      'Personal Matter',
      'Family Emergency',
      'Bereavement / Compassionate',
      'TAR UMT Official / Sports Activity',
      'Other',
    ];

    final result = await showModalBottomSheet<Map<String, dynamic>?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final durationDays = isSingleDay
                ? 1
                : (endDate.difference(startDate).inDays + 1).clamp(1, 999);

            final isReasonFilled = reasonController.text.trim().isNotEmpty;
            final isDocumentAttached = attachedFileName != null && attachedFileBase64 != null;
            final isFormValid = isReasonFilled && isDocumentAttached;

            return GestureDetector(
              onTap: () => FocusScope.of(modalCtx).unfocus(),
              behavior: HitTestBehavior.opaque,
              child: Container(
                margin: EdgeInsets.only(
                  top: 40,
                  bottom: MediaQuery.of(modalCtx).viewInsets.bottom,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                    // Header Bar
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.event_note_rounded,
                              color: Color(0xFF2563EB), size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Apply for Student Leave',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F1F3D),
                                ),
                              ),
                              Text(
                                '${widget.user.name} (${widget.user.id})',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(sheetCtx),
                        ),
                      ],
                    ),
                    const Divider(height: 24),

                    // Date Selection Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Leave Duration',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                        Row(
                          children: [
                            Checkbox(
                              value: isSingleDay,
                              activeColor: const Color(0xFF2563EB),
                              onChanged: (val) {
                                setModalState(() {
                                  isSingleDay = val ?? true;
                                  if (isSingleDay) {
                                    endDate = startDate;
                                  }
                                });
                              },
                            ),
                            const Text(
                              'Single Day Leave',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Date Pickers Row
                    Row(
                      children: [
                        // Start Date
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: startDate,
                                firstDate: DateTime(2026, 1, 1),
                                lastDate: DateTime(2027, 12, 31),
                              );
                              if (picked != null) {
                                setModalState(() {
                                  startDate = picked;
                                  if (isSingleDay || endDate.isBefore(startDate)) {
                                    endDate = picked;
                                  }
                                });
                              }
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFCBD5E1)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isSingleDay ? 'Leave Date' : 'Start Date',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      const Icon(Icons.calendar_today_rounded,
                                          size: 15, color: Color(0xFF2563EB)),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          DateFormat('d MMM yyyy').format(startDate),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF0F1F3D),
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (!isSingleDay) ...[
                          const SizedBox(width: 10),
                          const Icon(Icons.arrow_forward_rounded,
                              size: 16, color: Color(0xFF94A3B8)),
                          const SizedBox(width: 10),
                          // End Date
                          Expanded(
                            child: InkWell(
                              onTap: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: endDate.isBefore(startDate)
                                      ? startDate
                                      : endDate,
                                  firstDate: startDate,
                                  lastDate: DateTime(2027, 12, 31),
                                );
                                if (picked != null) {
                                  setModalState(() {
                                    endDate = picked;
                                  });
                                }
                              },
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFFCBD5E1)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'End Date',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF64748B),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        const Icon(Icons.calendar_today_rounded,
                                            size: 15, color: Color(0xFF2563EB)),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            DateFormat('d MMM yyyy').format(endDate),
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF0F1F3D),
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Quick Range Picker Button & Duration summary
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFBFDBFE)),
                          ),
                          child: Text(
                            'Duration: $durationDays ${durationDays == 1 ? "Day" : "Days"}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            final pickedRange = await showDateRangePicker(
                              context: context,
                              firstDate: DateTime(2026, 1, 1),
                              lastDate: DateTime(2027, 12, 31),
                              initialDateRange: DateTimeRange(
                                start: startDate,
                                end: endDate,
                              ),
                            );
                            if (pickedRange != null) {
                              setModalState(() {
                                startDate = pickedRange.start;
                                endDate = pickedRange.end;
                                isSingleDay = startDate.year == endDate.year &&
                                    startDate.month == endDate.month &&
                                    startDate.day == endDate.day;
                              });
                            }
                          },
                          icon: const Icon(Icons.date_range_rounded, size: 14),
                          label: const Text(
                            'Calendar Range Picker',
                            style: TextStyle(fontSize: 12),
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF2563EB),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Reason Category Dropdown
                    const Text(
                      'Reason Category',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F1F3D),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: reasonCategory,
                          items: categories.map((cat) {
                            return DropdownMenuItem(
                              value: cat,
                              child: Text(
                                cat,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF0F1F3D),
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setModalState(() => reasonCategory = val);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Reason Description Field
                    Row(
                      children: [
                        const Text(
                          'Detailed Reason',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: isReasonFilled ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            isReasonFilled ? 'Filled' : '* Required',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isReasonFilled ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: reasonController,
                      focusNode: reasonFocusNode,
                      autofocus: false,
                      maxLines: 3,
                      onChanged: (_) => setModalState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Provide specific reason (e.g. Fever and flu with MC, family event, tournament representation)...',
                        hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                        filled: true,
                        fillColor: isReasonFilled ? const Color(0xFFF8FAFC) : const Color(0xFFFFF1F2),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: isReasonFilled ? const Color(0xFFCBD5E1) : const Color(0xFFEF4444),
                            width: isReasonFilled ? 1.0 : 1.5,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: isReasonFilled ? const Color(0xFFCBD5E1) : const Color(0xFFEF4444),
                            width: isReasonFilled ? 1.0 : 1.5,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: isReasonFilled ? const Color(0xFF2563EB) : const Color(0xFFDC2626),
                            width: 1.5,
                          ),
                        ),
                        contentPadding: const EdgeInsets.all(12),
                      ),
                    ),
                    if (!isReasonFilled) ...[
                      const SizedBox(height: 4),
                      const Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                          SizedBox(width: 4),
                          Text(
                            'Please provide a detailed explanation for your leave',
                            style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),

                    // Supporting Document Attachment
                    Row(
                      children: [
                        const Text(
                          'Supporting Document (MC / Proof)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: isDocumentAttached ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            isDocumentAttached ? 'Attached' : '* Required',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isDocumentAttached ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (attachedFileName == null) ...[
                      OutlinedButton.icon(
                        onPressed: () async {
                          FocusManager.instance.primaryFocus?.unfocus();
                          try {
                            final file = await openFile(
                              acceptedTypeGroups: const [
                                XTypeGroup(
                                  label: 'Documents & Images',
                                  extensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
                                ),
                              ],
                            );
                            if (file != null) {
                              final bytes = await file.readAsBytes();
                              final b64 = base64Encode(bytes);
                              setModalState(() {
                                attachedFileName = file.name;
                                attachedFileBase64 = b64;
                              });
                            }
                          } catch (e) {
                            debugPrint('File picker error: $e');
                          }
                        },
                        icon: const Icon(Icons.attach_file_rounded, size: 16),
                        label: const Text('Upload Required Supporting Document (MC / Proof)'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          backgroundColor: const Color(0xFFFFF1F2),
                          side: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                          SizedBox(width: 4),
                          Text(
                            'Medical certificate (MC) or supporting document is mandatory',
                            style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF86EFAC)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle_rounded, size: 18, color: Color(0xFF16A34A)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                attachedFileName!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF15803D),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.cancel, size: 16, color: Color(0xFF15803D)),
                              onPressed: () {
                                setModalState(() {
                                  attachedFileName = null;
                                  attachedFileBase64 = null;
                                });
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),

                    // Information Note
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline_rounded, size: 15, color: Color(0xFF64748B)),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Submitted application will be in "Pending" status for admin approval. When approved, attendance records within the leave dates will show status "Leave" and be counted as present.',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF475569),
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Submit Button (Disabled until all required fields are complete)
                    ElevatedButton(
                      onPressed: (!isFormValid || isSubmitting)
                          ? null
                          : () async {
                              FocusManager.instance.primaryFocus?.unfocus();

                              final reason = reasonController.text.trim();
                              if (reason.isEmpty || attachedFileName == null || attachedFileBase64 == null) {
                                return;
                              }

                              final startStr = DateFormat('yyyy-MM-dd').format(startDate);
                              final endStr = DateFormat('yyyy-MM-dd').format(isSingleDay ? startDate : endDate);
                              final dateDisplayStr = isSingleDay
                                  ? '${DateFormat('d MMM yyyy').format(startDate)} (1 Day)'
                                  : '${DateFormat('d MMM yyyy').format(startDate)} - ${DateFormat('d MMM yyyy').format(endDate)} ($durationDays Days)';

                              // 1. Confirmation Pop Up Dialog
                              final confirm = await showDialog<bool>(
                                context: modalCtx,
                                builder: (confirmCtx) => AlertDialog(
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  title: const Row(
                                    children: [
                                      Icon(Icons.help_outline_rounded, color: Color(0xFF2563EB), size: 24),
                                      SizedBox(width: 8),
                                      Text(
                                        'Confirm Leave Application',
                                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                                      ),
                                    ],
                                  ),
                                  content: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Are you sure you want to submit this leave application?',
                                        style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
                                      ),
                                      const SizedBox(height: 12),
                                      Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF8FAFC),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: const Color(0xFFCBD5E1)),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                const SizedBox(
                                                  width: 80,
                                                  child: Text(
                                                    'Student:',
                                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    '${widget.user.name} (${widget.user.id})',
                                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D)),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                const SizedBox(
                                                  width: 80,
                                                  child: Text(
                                                    'Duration:',
                                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    dateDisplayStr,
                                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D)),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                const SizedBox(
                                                  width: 80,
                                                  child: Text(
                                                    'Category:',
                                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    reasonCategory,
                                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D)),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                const SizedBox(
                                                  width: 80,
                                                  child: Text(
                                                    'Reason:',
                                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    reason,
                                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D)),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            if (attachedFileName != null) ...[
                                              const SizedBox(height: 6),
                                              Row(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  const SizedBox(
                                                    width: 80,
                                                    child: Text(
                                                      'Document:',
                                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: Text(
                                                      attachedFileName!,
                                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F1F3D)),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      const Text(
                                        'Status will be set to "Pending" awaiting administrative review.',
                                        style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8), fontStyle: FontStyle.italic),
                                      ),
                                    ],
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(confirmCtx, false),
                                      child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
                                    ),
                                    ElevatedButton(
                                      onPressed: () => Navigator.pop(confirmCtx, true),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: widget.theme.primary,
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                      ),
                                      child: const Text('Confirm & Submit', style: TextStyle(fontWeight: FontWeight.w700)),
                                    ),
                                  ],
                                ),
                              );

                              if (confirm != true) return;

                              setModalState(() => isSubmitting = true);

                              try {
                                final res = await FirebaseRealtimeService.applyLeaveApplication(
                                  studentId: widget.user.id,
                                  studentName: widget.user.name,
                                  startDate: startStr,
                                  endDate: endStr,
                                  reasonCategory: reasonCategory,
                                  reason: reason,
                                  supportingDocument: attachedFileName,
                                  documentData: attachedFileBase64,
                                );

                                final isSuccess = res['success'] == true || res['status'] == 'success';

                                if (isSuccess) {
                                  final newAppId = (res['application_id'] ?? res['data']?['application_id'] ?? '').toString();
                                  if (sheetCtx.mounted) {
                                    Navigator.pop(sheetCtx, {
                                      'success': true,
                                      'application_id': newAppId,
                                    });
                                  }
                                  return;
                                } else {
                                  setModalState(() => isSubmitting = false);
                                  if (!mounted || !modalCtx.mounted) return;
                                  // 3. Fail Pop Up Dialog
                                  await showDialog(
                                    context: modalCtx,
                                    builder: (failCtx) => AlertDialog(
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                      title: const Row(
                                        children: [
                                          Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 26),
                                          SizedBox(width: 10),
                                          Text(
                                            'Submission Failed',
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF991B1B),
                                            ),
                                          ),
                                        ],
                                      ),
                                      content: Text(
                                        res['message']?.toString() ?? 'Unable to submit your leave application. Please try again.',
                                        style: const TextStyle(fontSize: 13, color: Color(0xFF334155), height: 1.4),
                                      ),
                                      actions: [
                                        ElevatedButton(
                                          onPressed: () => Navigator.pop(failCtx),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFFDC2626),
                                            foregroundColor: Colors.white,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                          ),
                                          child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w700)),
                                        ),
                                      ],
                                    ),
                                  );
                                }
                              } catch (e) {
                                setModalState(() => isSubmitting = false);
                                if (!mounted || !modalCtx.mounted) return;
                                await showDialog(
                                  context: modalCtx,
                                  builder: (failCtx) => AlertDialog(
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                    title: const Row(
                                      children: [
                                        Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 26),
                                        SizedBox(width: 10),
                                        Text(
                                          'Submission Error',
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF991B1B),
                                          ),
                                        ),
                                      ],
                                    ),
                                    content: Text(
                                      'An error occurred while submitting: $e',
                                      style: const TextStyle(fontSize: 13, color: Color(0xFF334155), height: 1.4),
                                    ),
                                    actions: [
                                      ElevatedButton(
                                        onPressed: () => Navigator.pop(failCtx),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFFDC2626),
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                        ),
                                        child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w700)),
                                      ),
                                    ],
                                  ),
                                );
                              }
                              },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isFormValid ? widget.theme.primary : const Color(0xFFCBD5E1),
                        disabledBackgroundColor: const Color(0xFFE2E8F0),
                        foregroundColor: Colors.white,
                        disabledForegroundColor: const Color(0xFF94A3B8),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: isSubmitting
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  isFormValid ? Icons.send_rounded : Icons.lock_outline_rounded,
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isFormValid
                                      ? 'Submit Leave Application'
                                      : 'Complete All Required Details to Submit',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
  reasonFocusNode.dispose();
  reasonController.dispose();

  if (result != null && result['success'] == true) {
    final newAppId = result['application_id']?.toString() ?? '';
    await Future.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    await _fetchLeaveApplications();
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (successCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 26),
            SizedBox(width: 10),
            Text(
              'Application Submitted',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Color(0xFF166534),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your leave application has been submitted successfully!',
              style: TextStyle(fontSize: 13, color: Color(0xFF334155), height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF86EFAC)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (newAppId.isNotEmpty) ...[
                    Text(
                      'Application ID: $newAppId',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                        color: Color(0xFF166534),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  const Row(
                    children: [
                      Icon(Icons.schedule_rounded, size: 14, color: Color(0xFFB45309)),
                      SizedBox(width: 5),
                      Text(
                        'Status: Pending Admin Approval',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFB45309),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Your application is now awaiting admin review. Once approved, scheduled class attendance will automatically show "Leave" and count as present in your attendance rate.',
                    style: TextStyle(
                      fontSize: 11,
                      color: Color(0xFF15803D),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(successCtx),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

  Widget _buildLeaveApplicationView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Title & Apply Button Row
        LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 420;
            return isNarrow
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Leave Applications',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F1F3D),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ElevatedButton.icon(
                        onPressed: _openApplyLeaveModal,
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Apply Leave'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: widget.theme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Leave Applications',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _openApplyLeaveModal,
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Apply Leave'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: widget.theme.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ],
                  );
          },
        ),
        const SizedBox(height: 14),

        // Status Filter Tabs (All, Pending, Approved, Rejected)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final tab in ['All', 'Pending', 'Approved', 'Rejected']) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(
                      '$tab (${_getLeaveStatusCount(tab)})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _leaveFilterStatus == tab
                            ? const Color(0xFFF5F0E8)
                            : const Color(0xFF475569),
                      ),
                    ),
                    selected: _leaveFilterStatus == tab,
                    onSelected: (_) => setState(() => _leaveFilterStatus = tab),
                    backgroundColor: const Color(0xFFEDE6D6),
                    selectedColor: widget.theme.sidebarBg,
                    showCheckmark: false,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(
                        color: _leaveFilterStatus == tab
                            ? widget.theme.sidebarBg
                            : const Color(0xFFDDD3BE),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // List of applications or empty state
        if (_isLoadingLeaves)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_displayedLeaveApplications.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.event_available_rounded,
                  size: 48,
                  color: Color(0xFFCBD5E1),
                ),
                const SizedBox(height: 12),
                Text(
                  _leaveFilterStatus == 'All'
                      ? 'No Leave Applications Yet'
                      : 'No $_leaveFilterStatus Leave Applications',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Apply for leave to excuse scheduled classes. Approved leaves are counted as present in your attendance calculation.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _openApplyLeaveModal,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Apply for Leave'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: widget.theme.primary,
                    side: BorderSide(color: widget.theme.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          ..._displayedLeaveApplications.map((leave) {
            final isPending = leave.status.toLowerCase().contains('pending');
            final isApproved = leave.status.toLowerCase().contains('approved');
            final isRejected = leave.status.toLowerCase().contains('rejected');

            return Container(
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isApproved
                      ? const Color(0xFFBBF7D0)
                      : isRejected
                          ? const Color(0xFFFECDD3)
                          : const Color(0xFFE2E8F0),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x08000000),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top row: ID, category badge, and status pill
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: leave.statusBgColor,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            leave.categoryIcon,
                            size: 20,
                            color: leave.statusColor,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                leave.reasonCategory,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F1F3D),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${leave.id}  ·  Applied: ${leave.createdAt ?? "Recently"}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF94A3B8),
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: leave.statusBgColor,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: leave.statusBorderColor),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isApproved
                                    ? Icons.check_circle_rounded
                                    : isRejected
                                        ? Icons.cancel_rounded
                                        : Icons.schedule_rounded,
                                size: 12,
                                color: leave.statusColor,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                leave.status.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: leave.statusColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const Divider(height: 20, color: Color(0xFFF1F5F9)),

                    // Dates and Duration
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.date_range_rounded,
                              size: 18, color: Color(0xFF2563EB)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Leave Duration & Dates',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  leave.dateRangeDisplay,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F1F3D),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: const Color(0xFFBFDBFE)),
                            ),
                            child: Text(
                              leave.formattedDuration,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Detailed Reason
                    const Text(
                      'Reason for Leave:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      leave.reason,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF334155),
                        height: 1.4,
                      ),
                    ),

                    // Supporting Document section if attached
                    if (leave.supportingDocument != null &&
                        leave.supportingDocument!.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: () => _viewLeaveSupportingDocument(leave),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFBFDBFE)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.attach_file_rounded,
                                  size: 15, color: Color(0xFF2563EB)),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  leave.supportingDocument!,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF1D4ED8),
                                    decoration: TextDecoration.underline,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.visibility_outlined,
                                  size: 14, color: Color(0xFF2563EB)),
                            ],
                          ),
                        ),
                      ),
                    ],

                    // Admin Remarks & Attendance Policy Banner
                    if (isApproved) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF86EFAC)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.verified_rounded,
                                size: 16, color: Color(0xFF16A34A)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Approved by Admin · Counted as Present',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF166534),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Attendance for scheduled classes on ${leave.startDate == leave.endDate ? leave.startDate : "${leave.startDate} to ${leave.endDate}"} is marked as "Leave" with reason "${leave.reason}". Calculated as present towards attendance percentage.',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF15803D),
                                    ),
                                  ),
                                  if (leave.adminRemarks != null &&
                                      leave.adminRemarks!.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Admin Remarks: ${leave.adminRemarks}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontStyle: FontStyle.italic,
                                        color: Color(0xFF166534),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (isPending) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.schedule_rounded,
                                size: 16, color: Color(0xFFB45309)),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Awaiting admin review. When approved, class attendance will automatically show Leave and count as present.',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFB45309),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (isRejected) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFECDD3)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.cancel_rounded,
                                size: 16, color: Color(0xFFDC2626)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Leave application rejected: ${leave.adminRemarks ?? "Please contact your faculty office."}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF991B1B),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Action Buttons Row (only for Pending leave applications)
                    if (isPending) ...[
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _confirmCancelLeaveApplication(leave),
                            icon: const Icon(Icons.cancel_outlined,
                                size: 14, color: Color(0xFFDC2626)),
                            label: const Text(
                              'Cancel Application',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFFFCA5A5)),
                              foregroundColor: const Color(0xFFDC2626),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
