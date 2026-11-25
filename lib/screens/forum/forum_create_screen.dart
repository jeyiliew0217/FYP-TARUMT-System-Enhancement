import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/forum_models.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/device_notification_service.dart';
import 'package:tarumt_portal_1/services/firebase_realtime_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/widgets/custom_switch.dart';
import 'package:tarumt_portal_1/widgets/safe_image_widget.dart';
import 'package:tarumt_portal_1/widgets/swipeable_image_gallery.dart';

const List<String> kAvailableForumCategories = [
  'Announcements',
  'Academic',
  'Assignments & Coursework',
  'Final Year Project (FYP)',
  'Study Groups',
  'General & Campus Life',
  'Events & Student Activities',
  'Careers & Internships',
];

class ForumCreateScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;
  final VoidCallback onCancel;
  final ValueChanged<ForumPost> onPostCreated;

  const ForumCreateScreen({
    super.key,
    required this.user,
    required this.theme,
    required this.onCancel,
    required this.onPostCreated,
  });

  @override
  State<ForumCreateScreen> createState() => _ForumCreateScreenState();
}

class _ForumCreateScreenState extends State<ForumCreateScreen> {
  late String _selectedCategory;
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();
  final FocusNode _titleFocusNode = FocusNode();
  final FocusNode _bodyFocusNode = FocusNode();
  final List<String> _images = [];
  bool _isAnon = false;
  bool _isSubmitting = false;
  bool _isGeneratingAiImage = false;

  static const int kMaxTitleLength = 150;
  static const int kMaxContentLength = 2000;
  static const int kMaxImages = 12;

  final ImagePicker _picker = ImagePicker();

  /// Students and Staff are strictly not allowed to select the Announcements category
  bool get _canSelectAnnouncements {
    final uid = widget.user.id.toUpperCase();
    final isStaff = widget.user.role == UserRole.staff || uid.startsWith('S');
    final isStudent = widget.user.role == UserRole.student || (!uid.startsWith('S') && !uid.startsWith('A'));
    if (isStaff || isStudent) return false;
    return uid.startsWith('A') || (widget.user.permissions ?? '').toUpperCase().contains('ADMIN');
  }

  /// Categories available to the current user
  List<String> get _availableCategories {
    if (_canSelectAnnouncements) {
      return kAvailableForumCategories;
    }
    return kAvailableForumCategories.where((c) => c != 'Announcements').toList();
  }

  bool get _isFormValid =>
      _titleController.text.trim().isNotEmpty &&
      _bodyController.text.trim().isNotEmpty &&
      _images.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final cats = _availableCategories;
    _selectedCategory = cats.contains('General & Campus Life') ? 'General & Campus Life' : cats.first;
    _titleController.addListener(() => setState(() {}));
    _bodyController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    _titleFocusNode.dispose();
    _bodyFocusNode.dispose();
    super.dispose();
  }

  /// Select multiple images from album / files on PC (laptop) and phones (Android/iOS)
  Future<void> _pickImagesFromAlbum() async {
    final remainingSlots = kMaxImages - _images.length;
    if (remainingSlots <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maximum limit of 12 images reached.')),
      );
      return;
    }

    List<XFile> pickedFiles = [];
    bool pluginError = false;

    // 1. Primary Method: file_selector openFiles (works natively on Windows Laptop/PC, macOS, Linux, Web, and Mobile)
    try {
      const XTypeGroup typeGroup = XTypeGroup(
        label: 'images',
        extensions: <String>['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'],
        mimeTypes: <String>['image/jpeg', 'image/png', 'image/webp', 'image/gif'],
      );
      pickedFiles = await openFiles(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
    } catch (e1) {
      debugPrint('file_selector openFiles fallback: $e1');
      // 2. Secondary Method: image_picker pickMultiImage (for Android/iOS phone gallery)
      try {
        pickedFiles = await _picker.pickMultiImage(
          imageQuality: 75,
          maxWidth: 1200,
          maxHeight: 1200,
          limit: remainingSlots,
        );
      } catch (e2) {
        debugPrint('image_picker pickMultiImage fallback: $e2');
        // 3. Tertiary Method: image_picker pickImage single gallery item
        try {
          final single = await _picker.pickImage(
            source: ImageSource.gallery,
            imageQuality: 75,
            maxWidth: 1200,
            maxHeight: 1200,
          );
          if (single != null) {
            pickedFiles = [single];
          }
        } catch (e3) {
          debugPrint('image_picker single pick failed: $e3');
          if (e1.toString().contains('MissingPluginException') ||
              e2.toString().contains('MissingPluginException') ||
              e3.toString().contains('MissingPluginException')) {
            pluginError = true;
          }
        }
      }
    }

    if (pluginError && pickedFiles.isEmpty) {
      if (mounted) {
        _showPluginRebuildDialog();
      }
      return;
    }

    if (pickedFiles.isEmpty) return;

    int addedCount = 0;
    for (final file in pickedFiles) {
      if (_images.length >= kMaxImages) break;
      try {
        final bytes = await file.readAsBytes();
        final base64String = base64Encode(bytes);
        final ext = file.name.split('.').last.toLowerCase();
        final mimeType = (ext == 'png')
            ? 'image/png'
            : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
        final dataUri = 'data:$mimeType;base64,$base64String';

        if (!_images.contains(dataUri)) {
          _images.add(dataUri);
          addedCount++;
        }
      } catch (err) {
        debugPrint('Error reading image file: $err');
      }
    }

    if (mounted) {
      setState(() {});
      if (addedCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Added $addedCount image(s) from album/files.'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    }
  }

  void _showPluginRebuildDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.restart_alt, color: Color(0xFF2563EB)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Restart App to Enable Album Picker',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: const Text(
          'A new native plugin for Windows & mobile album picking was just installed. '
          'Please stop the app and run "flutter run" again so the native code is compiled.\n\n'
          'In the meantime, you can use the "Generate Image" button.',
          style: TextStyle(fontSize: 13, height: 1.5, color: Color(0xFF334155)),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.theme.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('OK, Got it'),
          ),
        ],
      ),
    );
  }

  void _removeImage(int index) {
    setState(() {
      _images.removeAt(index);
    });
  }

  /// AI Generates a high-quality cover image with a random background color/gradient and post title text
  Future<void> _generateAiImage() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a post title first to generate an image.')),
      );
      return;
    }

    if (_images.length >= kMaxImages) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maximum limit of 12 images reached.')),
      );
      return;
    }

    setState(() {
      _isGeneratingAiImage = true;
    });

    try {
      // Curated rich color palette pairs for random vibrant background
      final palettes = [
        [const Color(0xFF1E3A8A), const Color(0xFF3B82F6)], // Sapphire Blue
        [const Color(0xFF065F46), const Color(0xFF10B981)], // Emerald Forest
        [const Color(0xFF581C87), const Color(0xFF8B5CF6)], // Royal Violet
        [const Color(0xFF831843), const Color(0xFFEC4899)], // Rose Ruby
        [const Color(0xFF7C2D12), const Color(0xFFEA580C)], // Sunset Orange
        [const Color(0xFF134E4A), const Color(0xFF0D9488)], // Deep Teal
        [const Color(0xFF312E81), const Color(0xFF4F46E5)], // Indigo Night
        [const Color(0xFF701A75), const Color(0xFFC026D3)], // Fuchsia Bloom
        [const Color(0xFF0F172A), const Color(0xFF334155)], // Slate Charcoal
        [const Color(0xFF78350F), const Color(0xFFD97706)], // Amber Gold
        [const Color(0xFF0C4A6E), const Color(0xFF0284C7)], // Oceanic Sky
        [const Color(0xFF365314), const Color(0xFF65A30D)], // Lime Forest
      ];

      final random = Random();
      final selectedColors = palettes[random.nextInt(palettes.length)];

      const double width = 800;
      const double height = 500;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));

      // 1. Draw random vibrant gradient background
      final bgPaint = Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 0),
          const Offset(width, height),
          selectedColors,
        );
      canvas.drawRect(const Rect.fromLTWH(0, 0, width, height), bgPaint);

      // 2. Add subtle ambient glow circles for visual depth
      final glowPaint1 = Paint()
        ..color = Colors.white.withValues(alpha: 0.09)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(width * 0.85, height * 0.15), 180, glowPaint1);

      final glowPaint2 = Paint()
        ..color = Colors.black.withValues(alpha: 0.15)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(Offset(width * 0.1, height * 0.9), 160, glowPaint2);

      // 3. Inner decorative border
      final borderPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(24, 24, width - 48, height - 48),
          const Radius.circular(20),
        ),
        borderPaint,
      );

      // 4. Category pill badge
      final categoryBadge = '✨ ${_selectedCategory.toUpperCase()}';
      final categoryPainter = TextPainter(
        text: TextSpan(
          text: categoryBadge,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.92),
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width - 96);
      categoryPainter.paint(canvas, const Offset(48, 48));

      // 5. Post title text painter with drop shadow
      final titlePainter = TextPainter(
        text: TextSpan(
          text: title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 38,
            fontWeight: FontWeight.w900,
            height: 1.25,
            letterSpacing: 0.3,
            shadows: [
              Shadow(
                color: Color(0x66000000),
                offset: Offset(2, 3),
                blurRadius: 8,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 4,
        ellipsis: '...',
      )..layout(maxWidth: width - 96);

      // Center title vertically in the card
      final titleY = ((height - titlePainter.height) / 2).clamp(110.0, 320.0);
      titlePainter.paint(canvas, Offset(48, titleY));

      // 6. Watermark footer
      final footerPainter = TextPainter(
        text: TextSpan(
          text: 'TAR UMT CAMPUS FORUM · AI GENERATED COVER',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.65),
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width - 96);
      footerPainter.paint(canvas, const Offset(48, height - 58));

      // End recording and produce PNG image
      final picture = recorder.endRecording();
      final img = await picture.toImage(width.toInt(), height.toInt());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);

      if (byteData != null) {
        final bytes = byteData.buffer.asUint8List();
        final base64String = base64Encode(bytes);
        final dataUri = 'data:image/png;base64,$base64String';

        if (mounted) {
          setState(() {
            _images.add(dataUri);
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Row(
                children: [
                  Icon(Icons.auto_awesome, color: Colors.amber, size: 20),
                  SizedBox(width: 8),
                  Text('AI image generated and attached successfully!'),
                ],
              ),
              backgroundColor: Color(0xFF0F1F3D),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('Error generating AI image: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to generate image: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isGeneratingAiImage = false;
        });
      }
    }
  }

  /// Displays an informative dialog when AI moderation detects sensitive or negative content
  void _showModerationWarningDialog(Map<String, dynamic> moderation) {
    final rawViolations = moderation['violations'];
    final List<Map<String, dynamic>> violations = [];
    if (rawViolations is List) {
      for (final v in rawViolations) {
        if (v is Map) {
          violations.add(Map<String, dynamic>.from(v));
        }
      }
    }
    final remarks = moderation['remarks']?.toString() ??
        'Sensitive content detected. Please remove the flagged words before submitting.';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
        contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Color(0xFFFEE2E2),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.gpp_bad_rounded, color: Color(0xFFDC2626), size: 28),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Post Blocked by AI',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                  Text(
                    'Sensitive or negative content detected',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline, color: Color(0xFFDC2626), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          remarks,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF7F1D1D),
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'DETECTED ISSUES & REMARKS:',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 8),
                if (violations.isEmpty)
                  const Text('Sensitive content was detected.')
                else
                  ...violations.map((v) {
                    final field = v['field']?.toString() ?? 'Post';
                    final category = v['category']?.toString() ?? 'Policy Violation';
                    final message = v['message']?.toString() ?? '';
                    final flaggedList = (v['flagged_words'] is List)
                        ? (v['flagged_words'] as List).map((e) => e.toString()).toList()
                        : <String>[];

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F1F3D),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  field.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  category,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            message,
                            style: const TextStyle(fontSize: 13, color: Color(0xFF334155), height: 1.3),
                          ),
                          if (flaggedList.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                const Text(
                                  'Flagged word(s):',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                                ...flaggedList.map((fw) => Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEE2E2),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: const Color(0xFFFCA5A5)),
                                  ),
                                  child: Text(
                                    fw,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFB91C1C),
                                    ),
                                  ),
                                )),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx),
            icon: const Icon(Icons.edit, size: 16),
            label: const Text('Edit Post Content'),
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.theme.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showConfirmationDialog() async {
    // Unfocus immediately so software keyboard closes and does not point to description
    _titleFocusNode.unfocus();
    _bodyFocusNode.unfocus();
    FocusScope.of(context).unfocus();
    FocusManager.instance.primaryFocus?.unfocus();

    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();

    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a post title.')),
      );
      return;
    }

    if (body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter the content details.')),
      );
      return;
    }

    if (_images.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please attach at least one image to create a forum post.')),
      );
      return;
    }

    if (!_canSelectAnnouncements && _selectedCategory == 'Announcements') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Students and staff are not allowed to select the Announcements category.'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    // 1. Run AI Safety Check on Title, Content, and attached Images
    final moderation = await ApiService.moderateForumPost(
      title: title,
      content: body,
      images: _images,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    // 2. If sensitive / negative words detected, block publication immediately
    if (moderation['is_safe'] == false) {
      _showModerationWarningDialog(moderation);
      return;
    }

    // 3. If safe, proceed with Confirmation Dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.help_outline, color: widget.theme.primary),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Confirm Post Publication',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Are you sure you want to publish this post to the TAR UMT Community Forum?',
                style: TextStyle(fontSize: 14, color: Color(0xFF334155)),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF8F5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildConfirmRow('Category', _selectedCategory),
                    const SizedBox(height: 6),
                    _buildConfirmRow('Title', title),
                    const SizedBox(height: 6),
                    _buildConfirmRow(
                      'Display Author',
                      _isAnon ? 'Anonymous (Profile & Name Hidden)' : widget.user.name,
                    ),
                    const SizedBox(height: 6),
                    _buildConfirmRow('Attached Images', '${_images.length} / $kMaxImages'),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.theme.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirm & Publish'),
          ),
        ],
      ),
    );

    if (!mounted) return;

    // Unfocus again after dialog pops to prevent Flutter from restoring focus to Description
    _titleFocusNode.unfocus();
    _bodyFocusNode.unfocus();
    FocusScope.of(context).unfocus();
    FocusManager.instance.primaryFocus?.unfocus();

    if (confirmed == true) {
      _executeSubmit();
    }
  }

  Widget _buildConfirmRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 105,
          child: Text(
            '$label:',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF64748B),
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F1F3D),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _executeSubmit() async {
    _titleFocusNode.unfocus();
    _bodyFocusNode.unfocus();
    FocusScope.of(context).unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();

    if (_images.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please attach at least one image to create a forum post.')),
      );
      return;
    }

    if (!_canSelectAnnouncements && _selectedCategory == 'Announcements') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Students and staff are not allowed to select the Announcements category.'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    // Show non-dismissible loading pop up dialog while publishing
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (loadingCtx) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: CircularProgressIndicator(
                    strokeWidth: 3.5,
                    valueColor: AlwaysStoppedAnimation<Color>(widget.theme.primary),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Publishing Forum Post...',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F1F3D),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Syncing attached image(s) and publishing to TAR UMT Community Forum in real-time.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.3),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final authorName = widget.user.name;
    
    // Create in Firestore (real-time stream) with dual sync to MySQL
    final postId = await FirebaseRealtimeService.createForumPost(
      userId: widget.user.id,
      title: title,
      content: body,
      authorName: authorName,
      category: _selectedCategory,
      images: _images.isNotEmpty ? _images : null,
      isAnonymous: _isAnon,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    // Dismiss loading pop up dialog
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }

    if (postId != null) {
      final newPost = ForumPost(
        id: postId,
        userId: widget.user.id,
        title: title,
        body: body,
        author: _isAnon ? 'Anonymous' : authorName,
        role: widget.user.role,
        faculty: _isAnon ? '' : widget.user.faculty,
        category: _selectedCategory,
        date: 'Just now',
        replies: 0,
        views: 0,
        likeCount: 0,
        anonymous: _isAnon,
        images: _images.isNotEmpty ? List<String>.from(_images) : null,
      );

      // Trigger high-priority lock screen & heads-up pop-up notification on device
      DeviceNotificationService().showForumNotification(
        notifId: 'post_created_${newPost.id}',
        title: '📢 Forum Post Published',
        body: '"${newPost.title}" is now published in $_selectedCategory.',
        bigText: 'Your forum post "${newPost.title}" has been published to the TAR UMT Community Forum.\n\nTap to view your post.',
      );

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Post published successfully in real-time!'),
          backgroundColor: Color(0xFF10B981),
        ),
      );

      widget.onPostCreated(newPost);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to publish post. Please check your connection.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Back / Cancel Button
              TextButton.icon(
                onPressed: widget.onCancel,
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('Back to Forum'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF64748B),
                  padding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 12),

              // Form Container Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFD4C9B4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header using Wrap to prevent right overflow on mobile devices
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        const Text(
                          'Create New Post',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F1F3D),
                          ),
                        ),
                        Container(
                          constraints: const BoxConstraints(maxWidth: 240),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'Posting as: ${_isAnon ? "Anonymous" : widget.user.name}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF475569),
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // 1. Category Selector
                    const Text(
                      'SELECT CATEGORY',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF64748B),
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: _selectedCategory,
                      isExpanded: true,
                      items: _availableCategories.map((c) {
                        return DropdownMenuItem<String>(
                          value: c,
                          child: Text(
                            c,
                            style: const TextStyle(fontSize: 14),
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedCategory = val);
                        }
                      },
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFFD4C9B4),
                          ),
                        ),
                      ),
                    ),
                    if (!_canSelectAnnouncements)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Icon(Icons.lock_outline_rounded, size: 13, color: Color(0xFF94A3B8)),
                            SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                'Note: Announcements category is reserved for official campus administration only.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 18),

                    // 2. Title with Maximum Length
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'POST TITLE',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: _titleController.text.trim().isNotEmpty ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _titleController.text.trim().isNotEmpty ? 'Filled' : '* Required',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: _titleController.text.trim().isNotEmpty ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${_titleController.text.length} / $kMaxTitleLength max',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _titleController,
                      focusNode: _titleFocusNode,
                      enabled: !_isSubmitting,
                      maxLength: kMaxTitleLength,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Enter a clear and informative title...',
                        hintStyle: const TextStyle(fontSize: 14),
                        counterText: '',
                        filled: true,
                        fillColor: _titleController.text.trim().isNotEmpty ? Colors.white : const Color(0xFFFFF1F2),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: _titleController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                            width: _titleController.text.trim().isNotEmpty ? 1.0 : 1.5,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: _titleController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                            width: _titleController.text.trim().isNotEmpty ? 1.0 : 1.5,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: _titleController.text.trim().isNotEmpty ? widget.theme.primary : const Color(0xFFDC2626),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                    if (_titleController.text.trim().isEmpty) ...[
                      const SizedBox(height: 4),
                      const Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                          SizedBox(width: 4),
                          Text(
                            'Post title is required',
                            style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),

                    // 3. Content Details with Maximum Length
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'CONTENT DETAILS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: _bodyController.text.trim().isNotEmpty ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _bodyController.text.trim().isNotEmpty ? 'Filled' : '* Required',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: _bodyController.text.trim().isNotEmpty ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${_bodyController.text.length} / $kMaxContentLength max',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _bodyController,
                      focusNode: _bodyFocusNode,
                      enabled: !_isSubmitting,
                      maxLength: kMaxContentLength,
                      maxLines: 6,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Share your questions, thoughts, or coursework discussion here...',
                        hintStyle: const TextStyle(fontSize: 14),
                        counterText: '',
                        filled: true,
                        fillColor: _bodyController.text.trim().isNotEmpty ? Colors.white : const Color(0xFFFFF1F2),
                        contentPadding: const EdgeInsets.all(14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: _bodyController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                            width: _bodyController.text.trim().isNotEmpty ? 1.0 : 1.5,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: _bodyController.text.trim().isNotEmpty ? const Color(0xFFD4C9B4) : const Color(0xFFEF4444),
                            width: _bodyController.text.trim().isNotEmpty ? 1.0 : 1.5,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: _bodyController.text.trim().isNotEmpty ? widget.theme.primary : const Color(0xFFDC2626),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                    if (_bodyController.text.trim().isEmpty) ...[
                      const SizedBox(height: 4),
                      const Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                          SizedBox(width: 4),
                          Text(
                            'Post content is required',
                            style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),

                    // 4. Upload Images Section (Selected from Album / Files, max 12 images)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        RichText(
                          text: const TextSpan(
                            text: 'ATTACH IMAGES ',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF64748B),
                              fontFamily: 'monospace',
                            ),
                            children: [
                              TextSpan(
                                text: '(REQUIRED) *',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFDC2626),
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${_images.length} / $kMaxImages max',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _images.length >= kMaxImages ? const Color(0xFFDC2626) : const Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Action buttons: Pick from album or Generate AI Image
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _images.length >= kMaxImages ? null : _pickImagesFromAlbum,
                          icon: const Icon(Icons.photo_library, size: 18),
                          label: Text(
                            _images.isEmpty ? 'Select from Album' : 'Add More (${kMaxImages - _images.length} left)',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: widget.theme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: (_titleController.text.trim().isEmpty || _images.length >= kMaxImages || _isGeneratingAiImage)
                              ? null
                              : _generateAiImage,
                          icon: _isGeneratingAiImage
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.auto_awesome, size: 16),
                          label: Text(
                            _isGeneratingAiImage ? 'Generating...' : 'Generate Image',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF2563EB),
                            disabledForegroundColor: const Color(0xFF94A3B8),
                            side: BorderSide(
                              color: _titleController.text.trim().isEmpty
                                  ? const Color(0xFFE2E8F0)
                                  : const Color(0xFF3B82F6),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ],
                    ),

                    if (_images.isEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF1F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFEF4444)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFDC2626)),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'At least 1 image is required to publish a forum post',
                                style: TextStyle(fontSize: 12, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Thumbnails list
                    if (_images.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: List.generate(_images.length, (idx) {
                          return Stack(
                            children: [
                              GestureDetector(
                                onTap: () {
                                  openFullScreenImageViewer(
                                    context,
                                    images: _images,
                                    initialIndex: idx,
                                  );
                                },
                                child: Tooltip(
                                  message: 'Tap to view full image',
                                  child: Container(
                                    width: 80,
                                    height: 80,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0F172A),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: const Color(0xFFD4C9B4)),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        buildSafeImage(_images[idx], fit: BoxFit.cover),
                                        Positioned(
                                          bottom: 2,
                                          right: 2,
                                          child: Container(
                                            padding: const EdgeInsets.all(2),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(alpha: 0.55),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Icon(
                                              Icons.fullscreen,
                                              size: 13,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 2,
                                right: 2,
                                child: GestureDetector(
                                  onTap: () => _removeImage(idx),
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.close,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                bottom: 2,
                                left: 2,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '#${idx + 1}',
                                    style: const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                            ],
                          );
                        }),
                      ),
                    ],

                    const SizedBox(height: 20),
                    const Divider(height: 1, color: Color(0xFFF0EBE1)),
                    const SizedBox(height: 16),

                    // 5. Anonymity Toggle
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _isAnon ? const Color(0xFFEFF6FF) : const Color(0xFFFAF8F5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _isAnon ? const Color(0xFF93C5FD) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        children: [
                          CustomFlipSwitch(
                            value: _isAnon,
                            onChanged: (val) => setState(() => _isAnon = val),
                            activeColor: widget.theme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Post Anonymously',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F1F3D),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _isAnon
                                      ? 'Your student profile and real name will NOT be displayed to other users in the forum. (Recorded securely for moderation).'
                                      : 'Your student profile and name will be shown publicly as the author.',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // 6. Confirmation & Submit Button
                    ElevatedButton(
                      onPressed: (!_isFormValid || _isSubmitting) ? null : _showConfirmationDialog,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isFormValid ? widget.theme.primary : const Color(0xFFCBD5E1),
                        disabledBackgroundColor: const Color(0xFFE2E8F0),
                        foregroundColor: Colors.white,
                        disabledForegroundColor: const Color(0xFF94A3B8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: _isSubmitting
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                ),
                                SizedBox(width: 10),
                                Text(
                                  'AI Safety Checking...',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                ),
                              ],
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  _isFormValid ? Icons.send_rounded : Icons.lock_outline_rounded,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _isFormValid
                                      ? 'Publish Post'
                                      : 'Complete All Required Fields to Publish',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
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
}
