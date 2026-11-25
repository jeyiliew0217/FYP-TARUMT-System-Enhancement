import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/models/lost_found_models.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/firebase_realtime_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';
import 'package:tarumt_portal_1/widgets/safe_image_widget.dart';

class LostFoundChatScreen extends StatefulWidget {
  final AppUser user;
  final PortalTheme theme;
  final String matchId;
  final String lostItemId;
  final String foundItemId;
  final LostItem? currentItem;
  final LostItem? otherItem;
  final VoidCallback? onStatusChanged;

  const LostFoundChatScreen({
    super.key,
    required this.user,
    required this.theme,
    required this.matchId,
    required this.lostItemId,
    required this.foundItemId,
    this.currentItem,
    this.otherItem,
    this.onStatusChanged,
  });

  @override
  State<LostFoundChatScreen> createState() => _LostFoundChatScreenState();
}

class _LostFoundChatScreenState extends State<LostFoundChatScreen> {
  // Device-level static memory cache for match messages across transitions
  static final Map<String, List<LostFoundChatMessage>> _persistentMessageCache = {};
  static final Map<String, String> _persistentStatusCache = {};
  static final Map<String, String> _persistentProofCache = {};

  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _messageFocusNode = FocusNode();
  final ImagePicker _picker = ImagePicker();

  late String _activeMatchId;
  final List<LostFoundChatMessage> _optimisticMessages = [];
  List<LostFoundChatMessage> _serverMessages = [];
  StreamSubscription<List<LostFoundChatMessage>>? _chatSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _matchDocSubscription;
  bool _isLoadingMessages = true;
  bool _isActionLoading = false;
  String _currentStatus = 'Potential Match'; // 'Potential Match', 'Matched', 'Pending Claim', 'Closed'
  String? _proofImage;
  String? _finderId;
  String? _ownerId;

  bool get _isFinder {
    final myUid = widget.user.id.toLowerCase().replaceAll('student_', '').trim();
    if (_finderId != null && _finderId!.isNotEmpty) {
      final fUid = _finderId!.toLowerCase().replaceAll('student_', '').trim();
      return myUid == fUid;
    }
    if (widget.currentItem != null) {
      final curAuthor = (widget.currentItem!.userId ?? '').toLowerCase().replaceAll('student_', '').trim();
      if (curAuthor.isNotEmpty && curAuthor == myUid) {
        return widget.currentItem!.isFound;
      } else if (curAuthor.isNotEmpty) {
        return widget.currentItem!.isLost;
      }
    }
    if (widget.otherItem != null) {
      final otherAuthor = (widget.otherItem!.userId ?? '').toLowerCase().replaceAll('student_', '').trim();
      if (otherAuthor.isNotEmpty && otherAuthor == myUid) {
        return widget.otherItem!.isFound;
      } else if (otherAuthor.isNotEmpty) {
        return widget.otherItem!.isLost;
      }
    }
    return false;
  }

  bool get _isOwner {
    final myUid = widget.user.id.toLowerCase().replaceAll('student_', '').trim();
    if (_ownerId != null && _ownerId!.isNotEmpty) {
      final oUid = _ownerId!.toLowerCase().replaceAll('student_', '').trim();
      return myUid == oUid;
    }
    if (widget.currentItem != null) {
      final curAuthor = (widget.currentItem!.userId ?? '').toLowerCase().replaceAll('student_', '').trim();
      if (curAuthor.isNotEmpty && curAuthor == myUid) {
        return widget.currentItem!.isLost;
      } else if (curAuthor.isNotEmpty) {
        return widget.currentItem!.isFound;
      }
    }
    if (widget.otherItem != null) {
      final otherAuthor = (widget.otherItem!.userId ?? '').toLowerCase().replaceAll('student_', '').trim();
      if (otherAuthor.isNotEmpty && otherAuthor == myUid) {
        return widget.otherItem!.isLost;
      } else if (otherAuthor.isNotEmpty) {
        return widget.otherItem!.isFound;
      }
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _activeMatchId = widget.matchId;

    // 1. Instantly initialize match status from widget items or memory cache
    final currentStatusFromItem = (widget.currentItem?.status ?? '').trim();
    final otherStatusFromItem = (widget.otherItem?.status ?? '').trim();
    final bool isItemClosed = widget.currentItem?.isClosed == true ||
        ['closed', 'claimed', 'returned'].contains(currentStatusFromItem.toLowerCase()) ||
        widget.otherItem?.isClosed == true ||
        ['closed', 'claimed', 'returned'].contains(otherStatusFromItem.toLowerCase());

    if (_persistentStatusCache.containsKey(_activeMatchId)) {
      _currentStatus = _persistentStatusCache[_activeMatchId]!;
    } else if (isItemClosed) {
      _currentStatus = 'Closed';
      _persistentStatusCache[_activeMatchId] = 'Closed';
    } else if (currentStatusFromItem.isNotEmpty) {
      _currentStatus = currentStatusFromItem;
    } else if (otherStatusFromItem.isNotEmpty) {
      _currentStatus = otherStatusFromItem;
    }

    // 2. Instantly initialize proof image from items or cache
    if (_persistentProofCache.containsKey(_activeMatchId)) {
      _proofImage = _persistentProofCache[_activeMatchId];
    } else if (widget.currentItem?.proofImage != null && widget.currentItem!.proofImage!.isNotEmpty) {
      _proofImage = widget.currentItem!.proofImage;
    } else if (widget.otherItem?.proofImage != null && widget.otherItem!.proofImage!.isNotEmpty) {
      _proofImage = widget.otherItem!.proofImage;
    }

    // 3. Pre-populate from static message cache if available
    if (_persistentMessageCache.containsKey(_activeMatchId)) {
      _serverMessages = List.from(_persistentMessageCache[_activeMatchId]!);
      _isLoadingMessages = false;
    }

    _subscribeToChat();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _resolveMatchAndFetchDetails();
      }
    });
  }

  @override
  void dispose() {
    _chatSubscription?.cancel();
    _matchDocSubscription?.cancel();
    _messageController.dispose();
    _messageFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _subscribeToChat() {
    _chatSubscription?.cancel();
    _matchDocSubscription?.cancel();
    if (_activeMatchId.isEmpty) return;

    // Listen to parent match document in Firestore for live status updates (e.g. Unlinked, Matched) and 1-hour auto-claim
    _matchDocSubscription = FirebaseRealtimeService.streamMatchDoc(_activeMatchId).listen(
      (doc) async {
        if (!doc.exists || !mounted) return;
        final data = doc.data();
        if (data == null) return;
        final status = data['status']?.toString();
        final updatedAtStr = data['updated_at']?.toString();

        // If in Pending Claim and 1 hour has elapsed without selecting Claimed or Not, auto-update to Claimed (Closed)
        if (status != null && status.toLowerCase().contains('claim') && updatedAtStr != null) {
          final updatedAt = DateTime.tryParse(updatedAtStr);
          if (updatedAt != null && DateTime.now().difference(updatedAt).inMinutes >= 60) {
            await ApiService.confirmLostFoundClaimDetail(matchId: _activeMatchId, ownerId: widget.user.id);
            await FirebaseRealtimeService.syncMatchStatusToFirestore(
              matchId: _activeMatchId,
              status: 'Closed',
              lostItemId: widget.lostItemId,
              foundItemId: widget.foundItemId,
            );
            if (mounted) {
              setState(() {
                _currentStatus = 'Closed';
                _persistentStatusCache[_activeMatchId] = 'Closed';
              });
            }
            return;
          }
        }

        if (status != null && status.isNotEmpty && status != _currentStatus) {
          setState(() {
            _currentStatus = status;
            _persistentStatusCache[_activeMatchId] = status;
          });
        }
      },
      onError: (err) => debugPrint('Firestore match doc stream notice: $err'),
    );

    _chatSubscription = FirebaseRealtimeService.streamMatchMessages(_activeMatchId).listen(
      (messages) {
        if (mounted) {
          setState(() {
            _serverMessages = messages;
            _isLoadingMessages = false;
            _persistentMessageCache[_activeMatchId] = messages;
          });
          _scrollToBottom();
        }
      },
      onError: (err) {
        debugPrint('Firestore chat stream notice: $err');
        if (mounted) {
          setState(() => _isLoadingMessages = false);
        }
      },
    );
  }

  Future<void> _resolveMatchAndFetchDetails() async {
    final queryMatchId = (_activeMatchId.isNotEmpty && _activeMatchId != 'M00000001') ? _activeMatchId : null;
    final targetItemId = widget.lostItemId.isNotEmpty ? widget.lostItemId : widget.foundItemId;

    try {
      final detail = await ApiService.getLostFoundMatchDetail(
        matchId: queryMatchId,
        itemId: targetItemId.isNotEmpty ? targetItemId : null,
        userId: widget.user.id,
      );

      if (detail != null && mounted) {
        final realMatchId = detail['match_id']?.toString();
        final hasMatchChanged = realMatchId != null && realMatchId.isNotEmpty && realMatchId != _activeMatchId;
        final fetchedStatus = detail['match_status']?.toString();
        final fetchedProof = detail['proof_image']?.toString();
        final fetchedFinder = detail['found_user_id']?.toString();
        final fetchedOwner = detail['lost_user_id']?.toString();

        String targetStatus = _currentStatus;
        if (fetchedStatus != null && fetchedStatus.isNotEmpty) {
          final isAlreadyClosed = _currentStatus.toLowerCase() == 'closed' ||
              _currentStatus.toLowerCase() == 'claimed' ||
              _currentStatus.toLowerCase() == 'returned' ||
              widget.currentItem?.isClosed == true ||
              widget.otherItem?.isClosed == true;
          if (isAlreadyClosed || ['closed', 'claimed', 'returned'].contains(fetchedStatus.toLowerCase())) {
            targetStatus = 'Closed';
          } else {
            targetStatus = fetchedStatus;
          }
        }

        final hasStatusChanged = targetStatus != _currentStatus;
        final hasProofChanged = fetchedProof != null && fetchedProof.isNotEmpty && fetchedProof != _proofImage;
        final hasFinderChanged = fetchedFinder != null && fetchedFinder.isNotEmpty && fetchedFinder != _finderId;
        final hasOwnerChanged = fetchedOwner != null && fetchedOwner.isNotEmpty && fetchedOwner != _ownerId;

        if (hasMatchChanged || hasStatusChanged || hasProofChanged || hasFinderChanged || hasOwnerChanged) {
          setState(() {
            if (hasMatchChanged) _activeMatchId = realMatchId;
            _currentStatus = targetStatus;
            _persistentStatusCache[_activeMatchId] = _currentStatus;
            if (hasProofChanged) {
              _proofImage = fetchedProof;
              _persistentProofCache[_activeMatchId] = _proofImage!;
            }
            if (fetchedFinder != null) _finderId = fetchedFinder;
            if (fetchedOwner != null) _ownerId = fetchedOwner;
          });

          if (hasMatchChanged) {
            if (_persistentMessageCache.containsKey(_activeMatchId)) {
              _serverMessages = List.from(_persistentMessageCache[_activeMatchId]!);
            }
            _subscribeToChat();
          }
        }
      }
    } catch (_) {}

    // Ensure parent document exists in Firestore asynchronously without blocking
    FirebaseRealtimeService.syncMatchStatusToFirestore(
      matchId: _activeMatchId,
      status: _currentStatus,
      lostItemId: widget.lostItemId,
      foundItemId: widget.foundItemId,
      finderId: _finderId,
      ownerId: _ownerId,
      proofImage: _proofImage,
    ).catchError((_) {});
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage([String? textToSend]) async {
    final isUnlinked = ['unlinked', 'rejected', 'unmatched', 'dismissed'].contains(_currentStatus.toLowerCase());
    final isClosed = _currentStatus.toLowerCase() == 'closed' ||
        _currentStatus.toLowerCase() == 'claimed' ||
        _currentStatus.toLowerCase() == 'returned';

    if (isClosed || isUnlinked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFDC2626),
          content: Text('Cannot send messages in an unlinked or closed conversation.'),
        ),
      );
      return;
    }

    final text = textToSend ?? _messageController.text.trim();
    if (text.isEmpty) return;

    _messageController.clear();

    // Optimistically render message immediately in UI
    final tempMsg = LostFoundChatMessage(
      id: 'local_${DateTime.now().millisecondsSinceEpoch}',
      matchId: _activeMatchId,
      senderId: widget.user.id,
      senderName: widget.user.name,
      text: text,
      type: 'text',
      createdAt: DateTime.now(),
    );

    setState(() {
      _optimisticMessages.add(tempMsg);
      final cache = _persistentMessageCache[_activeMatchId] ?? [];
      _persistentMessageCache[_activeMatchId] = [...cache, tempMsg];
    });
    _scrollToBottom();

    try {
      await FirebaseRealtimeService.sendMatchMessage(
        matchId: _activeMatchId,
        senderId: widget.user.id,
        senderName: widget.user.name,
        text: text,
        type: 'text',
      );
    } catch (e) {
      debugPrint('Firestore sendMatchMessage notice: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFDC2626),
            content: Text('Firebase notice: $e'),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }

    _scrollToBottom();
  }

  // ─── ACTION 1: UNMATCHED (DISCONNECT MATCHING) ─────────────────────────
  Future<void> _handleUnmatch() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Unmatched?'),
        content: const Text(
          'This will disconnect the matching and return both posts to Pending status. The chatbox will end for texting, but will still be displayed in the text icon for record.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Unmatched', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isActionLoading = true);
    final res = await ApiService.unmatchLostFoundDetail(matchId: _activeMatchId);

    if (res != null && res['status'] == 'success') {
      final lostId = (res['lost_item_id']?.toString() ?? widget.lostItemId).trim();
      final foundId = (res['found_item_id']?.toString() ?? widget.foundItemId).trim();
      final foundNewStatus = (res['found_new_status']?.toString() ?? 'Pending').trim();
      final foundNewMatchedId = (res['found_new_matched_id']?.toString() ?? '').trim();

      setState(() {
        _currentStatus = 'Unmatched';
        _isActionLoading = false;
      });
      _persistentStatusCache[_activeMatchId] = 'Unmatched';

      await FirebaseRealtimeService.sendMatchMessage(
        matchId: _activeMatchId,
        senderId: widget.user.id,
        senderName: widget.user.name,
        text: '❌ Match disconnected (Unmatched). Chat has ended for texting and is kept in your records.',
        type: 'system',
      );
      await FirebaseRealtimeService.syncMatchStatusToFirestore(
        matchId: _activeMatchId,
        status: 'Unmatched',
        lostItemId: lostId,
        foundItemId: foundId,
      );
      if (lostId.isNotEmpty) {
        await FirebaseRealtimeService.updateLostFoundItemStatus(
          itemId: lostId,
          status: 'Pending',
          matchedItemId: '',
        );
      }
      if (foundId.isNotEmpty) {
        await FirebaseRealtimeService.updateLostFoundItemStatus(
          itemId: foundId,
          status: foundNewStatus,
          matchedItemId: foundNewMatchedId,
        );
      }

      widget.onStatusChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF0F1F3D),
            content: Text('Match disconnected (Unmatched). Chat ended for texting and saved in text icon for record.'),
          ),
        );
      }
    } else {
      if (mounted) {
        setState(() => _isActionLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to unmatch. Please try again.')),
        );
      }
    }
  }

  // ─── ACTION 2 & 3: OWNER FOUND (REQUIRES PHOTO PROOF TO RETURN ITEM) ───
  Future<void> _handleHandoverWithProof() async {
    // Show modal to choose Camera or Gallery for required proof photo
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Owner Found — Proof Photo Required',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F1F3D)),
              ),
              const SizedBox(height: 6),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Please take or upload a photo as proof to return the item. (The chatbox will remain active for meeting details).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.camera_alt, color: Color(0xFF0F1F3D)),
                title: const Text('Take Photo Now (Camera)'),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library, color: Color(0xFF0F1F3D)),
                title: const Text('Upload Photo from Gallery / Device'),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null) return;

    try {
      String? base64String;
      try {
        final XFile? file = await _picker.pickImage(
          source: source,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 80,
        );
        if (file != null) {
          final bytes = await file.readAsBytes();
          base64String = 'data:image/jpeg;base64,${base64Encode(bytes)}';
        }
      } catch (e) {
        debugPrint('image_picker fallback: $e');
      }

      if (base64String == null) {
        try {
          const XTypeGroup typeGroup = XTypeGroup(
            label: 'images',
            extensions: <String>['jpg', 'jpeg', 'png', 'webp'],
          );
          final file = await openFile(acceptedTypeGroups: <XTypeGroup>[typeGroup]);
          if (file != null) {
            final bytes = await file.readAsBytes();
            base64String = 'data:image/jpeg;base64,${base64Encode(bytes)}';
          }
        } catch (err) {
          debugPrint('file_selector fallback error: $err');
        }
      }

      if (base64String == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Proof photo was cancelled. Owner Found requires a photo proof.')),
          );
        }
        return;
      }

      setState(() => _isActionLoading = true);

      final res = await ApiService.handoverLostFoundItemDetail(
        matchId: _activeMatchId,
        finderId: widget.user.id,
        proofImage: base64String,
      );

      if (res != null && res['status'] == 'success') {
        final lostId = (res['lost_item_id']?.toString() ?? widget.lostItemId).trim();
        final foundId = (res['found_item_id']?.toString() ?? widget.foundItemId).trim();

        setState(() {
          _currentStatus = 'Pending Claim';
          _proofImage = base64String;
        });
        _persistentStatusCache[_activeMatchId] = 'Pending Claim';
        _persistentProofCache[_activeMatchId] = base64String;

        await FirebaseRealtimeService.sendMatchMessage(
          matchId: _activeMatchId,
          senderId: widget.user.id,
          senderName: widget.user.name,
          text: '📸 Owner Found! Photo proof uploaded to return the item. Chat remains active for meeting details. Lost side can now select Claimed or Not.',
          type: 'system',
          imageUrl: base64String,
        );

        await FirebaseRealtimeService.syncMatchStatusToFirestore(
          matchId: _activeMatchId,
          status: 'Pending Claim',
          lostItemId: lostId,
          foundItemId: foundId,
          proofImage: base64String,
        );

        // Unlink any other competing lost posts connected with this found post, returning them to Pending & blocking their chatboxes
        final unlinkedMatches = res['unlinked_matches'] as List<dynamic>? ?? [];
        for (final unlinkedId in unlinkedMatches) {
          final mId = unlinkedId.toString();
          await FirebaseRealtimeService.syncMatchStatusToFirestore(
            matchId: mId,
            status: 'Unlinked',
          );
          await FirebaseRealtimeService.sendMatchMessage(
            matchId: mId,
            senderId: 'SYSTEM',
            senderName: 'Campus System',
            text: '🔒 This found post has been confirmed with another lost post. Your lost post has returned to Pending and this chatbox is blocked for texting.',
            type: 'system',
          );
        }

        final unlinkedLostIds = res['unlinked_lost_ids'] as List<dynamic>? ?? [];
        for (final lId in unlinkedLostIds) {
          final itemStr = lId.toString();
          if (itemStr.isNotEmpty) {
            await FirebaseRealtimeService.updateLostFoundItemStatus(
              itemId: itemStr,
              status: 'Pending',
              matchedItemId: '',
            );
          }
        }

        widget.onStatusChanged?.call();
        if (mounted) {
          setState(() => _isActionLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF16A34A),
              content: Text('Photo proof uploaded! Chatbox remains active for meeting details. Awaiting Lost side selection (Claimed / Not).'),
            ),
          );
        }
      } else {
        if (mounted) {
          setState(() => _isActionLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to submit proof. Please try again.')),
          );
        }
      }
    } catch (e) {
      debugPrint('Error picking proof image: $e');
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  // ─── ACTION 4: CLAIMED (LOST SIDE SELECTS CLAIMED -> BOTH POSTS CLOSED) ─
  Future<void> _handleConfirmClaimed() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Item Claimed?'),
        content: const Text(
          'Have you claimed and received your item? Selecting Claimed will close both Lost and Found posts and block this chatbox for further texting (still viewable in text icon for record).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Claimed', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isActionLoading = true);
    final res = await ApiService.confirmLostFoundClaimDetail(
      matchId: _activeMatchId,
      ownerId: widget.user.id,
    );

    if (res != null && res['status'] == 'success') {
      final lostId = (res['lost_item_id']?.toString() ?? widget.lostItemId).trim();
      final foundId = (res['found_item_id']?.toString() ?? widget.foundItemId).trim();

      setState(() => _currentStatus = 'Closed');
      _persistentStatusCache[_activeMatchId] = 'Closed';

      await FirebaseRealtimeService.sendMatchMessage(
        matchId: _activeMatchId,
        senderId: widget.user.id,
        senderName: widget.user.name,
        text: '🎉 Item confirmed Claimed! Both Lost and Found posts are now Closed.',
        type: 'system',
      );

      await FirebaseRealtimeService.syncMatchStatusToFirestore(
        matchId: _activeMatchId,
        status: 'Closed',
        lostItemId: lostId,
        foundItemId: foundId,
      );

      widget.onStatusChanged?.call();
      if (mounted) {
        setState(() => _isActionLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF16A34A),
            content: Text('Item Claimed! Both Lost and Found posts are Closed and chatbox is blocked for texting.'),
          ),
        );
      }
    } else {
      if (mounted) {
        setState(() => _isActionLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to confirm claim. Please try again.')),
        );
      }
    }
  }

  // ─── ACTION 5: NOT CLAIMED (LOST SIDE SELECTS NOT -> KEEP CHAT OPEN) ───
  Future<void> _handleDispute() async {
    final reasonController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Item Not Claimed Yet'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Confirm that you have NOT claimed/received the item yet? The posts will remain open and the chatbox will stay active for meeting coordination:'),
            const SizedBox(height: 10),
            TextField(
              controller: reasonController,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Optional note (e.g. Still coordinating meetup time / Not handed over yet)...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm Not Claimed', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isActionLoading = true);
    final note = reasonController.text.trim();
    final res = await ApiService.disputeLostFoundClaimDetail(
      matchId: _activeMatchId,
      ownerId: widget.user.id,
      reason: note,
    );

    if (res != null && res['status'] == 'success') {
      final lostId = (res['lost_item_id']?.toString() ?? widget.lostItemId).trim();
      final foundId = (res['found_item_id']?.toString() ?? widget.foundItemId).trim();

      setState(() {
        _currentStatus = 'Matched';
        _proofImage = null;
      });
      _persistentStatusCache[_activeMatchId] = 'Matched';
      _persistentProofCache.remove(_activeMatchId);

      await FirebaseRealtimeService.sendMatchMessage(
        matchId: _activeMatchId,
        senderId: widget.user.id,
        senderName: widget.user.name,
        text: note.isNotEmpty
            ? '⚠️ Lost side selected "Not Claimed": "$note". Chatbox remains active for meeting coordination.'
            : '⚠️ Lost side selected "Not Claimed": Item has not been claimed yet. Chatbox remains active for meeting coordination.',
        type: 'system',
      );
      await FirebaseRealtimeService.syncMatchStatusToFirestore(
        matchId: _activeMatchId,
        status: 'Matched',
        lostItemId: lostId,
        foundItemId: foundId,
        proofImage: '',
      );

      widget.onStatusChanged?.call();
      if (mounted) {
        setState(() => _isActionLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Marked as Not Claimed. Chatbox remains active for meeting details.')),
        );
      }
    } else {
      if (mounted) setState(() => _isActionLoading = false);
    }
  }

  // ─── VIEW FULL IMAGE MODAL ───────────────────────────────────────────
  void _showFullImageModal(String imageUrl, [String title = 'Photo Preview']) {
    if (imageUrl.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: const Color(0xFF0F1F3D),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 450),
              child: InteractiveViewer(
                child: buildSafeImage(imageUrl, fit: BoxFit.contain),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── VIEW PROOF PHOTO MODAL ────────────────────────────────────────────
  void _showProofPhotoModal() {
    if (_proofImage == null || _proofImage!.isEmpty) return;
    _showFullImageModal(_proofImage!, 'Handover Proof Photo');
  }

  // ─── PICK AND SEND PHOTO IN CHAT (CAMERA OR GALLERY) ───────────────────
  Future<void> _pickAndSendPhoto() async {
    final isUnlinked = ['unlinked', 'rejected', 'unmatched', 'dismissed'].contains(_currentStatus.toLowerCase());
    final isClosed = _currentStatus.toLowerCase() == 'closed' ||
        _currentStatus.toLowerCase() == 'claimed' ||
        _currentStatus.toLowerCase() == 'returned';
    if (isClosed || isUnlinked) return;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Send Photo in Chat',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Color(0xFF0F1F3D)),
              ),
              const SizedBox(height: 6),
              const Text(
                'Capture or select a photo to share with the other party',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.camera_alt, color: Color(0xFF0F1F3D)),
                title: const Text('Take Photo Now (Camera)'),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library, color: Color(0xFF0F1F3D)),
                title: const Text('Choose from Gallery (Album)'),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null) return;

    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 75,
      );

      if (file == null) return;

      final bytes = await file.readAsBytes();
      final base64String = 'data:image/jpeg;base64,${base64Encode(bytes)}';

      final tempMsg = LostFoundChatMessage(
        id: 'local_${DateTime.now().millisecondsSinceEpoch}',
        matchId: _activeMatchId,
        senderId: widget.user.id,
        senderName: widget.user.name,
        text: '📷 Photo attachment',
        type: 'image',
        imageUrl: base64String,
        createdAt: DateTime.now(),
      );

      setState(() {
        _optimisticMessages.add(tempMsg);
        final cache = _persistentMessageCache[_activeMatchId] ?? [];
        _persistentMessageCache[_activeMatchId] = [...cache, tempMsg];
      });
      _scrollToBottom();

      await FirebaseRealtimeService.sendMatchMessage(
        matchId: _activeMatchId,
        senderId: widget.user.id,
        senderName: widget.user.name,
        text: '📷 Photo attachment',
        type: 'image',
        imageUrl: base64String,
      );
    } catch (e) {
      debugPrint('Error sending photo in chat: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send photo: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isUnlinked = ['unlinked', 'rejected', 'unmatched', 'dismissed'].contains(_currentStatus.toLowerCase());
    final isClosed = _currentStatus.toLowerCase() == 'closed' ||
        _currentStatus.toLowerCase() == 'claimed' ||
        _currentStatus.toLowerCase() == 'returned';

    final hasProofSubmitted = (_proofImage != null && _proofImage!.isNotEmpty) ||
        _currentStatus.toLowerCase() == 'pending claim' ||
        _currentStatus.toLowerCase() == 'pending_claim' ||
        isClosed;

    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final isKeyboardOpen = viewInsetsBottom > 50 || _messageFocusNode.hasFocus;

    return Scaffold(
      backgroundColor: const Color(0xFFFAF8F5),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Match Coordination & Handover',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            Text(
              'Case #$_activeMatchId · $_currentStatus',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: Color(0xFF94A3B8)),
            ),
          ],
        ),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F1F3D),
        elevation: 0.5,
        actions: [
          if (!isClosed && !hasProofSubmitted && !isUnlinked)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: OutlinedButton.icon(
                onPressed: _handleUnmatch,
                icon: const Icon(Icons.link_off, size: 15, color: Color(0xFFDC2626)),
                label: const Text(
                  'Unmatched',
                  style: TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.bold, fontSize: 11.5),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: const Color(0xFFFEE2E2),
                  side: const BorderSide(color: Color(0xFFFCA5A5)),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          if (_proofImage != null && _proofImage!.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.photo_library_outlined),
              tooltip: 'View Handover Proof Photo',
              onPressed: _showProofPhotoModal,
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          // ─── 1. DUAL ITEM HEADER CARD ────────────────────────────────────
          _buildItemHeaderCard(isCompact: isKeyboardOpen),

          // ─── 2. STICKY CONTEXTUAL ACTION BAR ─────────────────────────────
          _buildContextualActionBar(isCompact: isKeyboardOpen),

          // ─── 3. REAL-TIME CHAT BODY ──────────────────────────────────────
          Expanded(
            child: Builder(
              builder: (context) {
                final List<LostFoundChatMessage> rawMessages = List.from(_serverMessages);
                for (final opt in _optimisticMessages) {
                  final alreadyInStream = _serverMessages.any((sm) =>
                    sm.id == opt.id ||
                    (sm.senderId == opt.senderId &&
                     sm.text == opt.text &&
                     sm.createdAt.difference(opt.createdAt).abs().inSeconds < 20)
                  );
                  if (!alreadyInStream) {
                    rawMessages.add(opt);
                  }
                }
                rawMessages.sort((a, b) => a.createdAt.compareTo(b.createdAt));

                // Deduplicate messages by id and guard against duplicate system messages
                final Set<String> seenIds = {};
                final List<LostFoundChatMessage> displayMessages = [];
                for (final msg in rawMessages) {
                  if (seenIds.contains(msg.id)) continue;
                  seenIds.add(msg.id);
                  if (msg.type == 'system') {
                    final isDupSystem = displayMessages.any((prev) =>
                      prev.type == 'system' &&
                      prev.text.trim() == msg.text.trim()
                    );
                    if (isDupSystem) continue;
                  }
                  displayMessages.add(msg);
                }

                Widget messageListWidget;
                if (displayMessages.isEmpty) {
                  messageListWidget = LayoutBuilder(
                    builder: (context, constraints) {
                      final isCompactHeight = constraints.maxHeight < 150;
                      return Center(
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (!isCompactHeight) ...[
                                Icon(Icons.forum_outlined, size: 28, color: Colors.grey.shade400),
                                const SizedBox(height: 6),
                              ],
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isCompactHeight) ...[
                                    Icon(Icons.forum_outlined, size: 16, color: Colors.grey.shade400),
                                    const SizedBox(width: 6),
                                  ],
                                  const Text(
                                    'No messages yet',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ],
                              ),
                              if (!isCompactHeight) ...[
                                const SizedBox(height: 4),
                                const Text(
                                  'Say hi and verify item details to coordinate the handover meetup!',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Color(0xFF64748B), fontSize: 11.5),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  );
                } else {
                  messageListWidget = ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    itemCount: displayMessages.length,
                    itemBuilder: (context, idx) {
                      final msg = displayMessages[idx];
                      final isMe = msg.senderId == widget.user.id;
                      final isSystem = msg.type == 'system';

                      if (isSystem) {
                        return _buildSystemMessageBubble(msg);
                      }
                      return _buildUserMessageBubble(msg, isMe);
                    },
                  );
                }

                if (_isLoadingMessages && displayMessages.isEmpty) {
                  return Stack(
                    children: [
                      messageListWidget,
                      const Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: LinearProgressIndicator(
                          minHeight: 2,
                          backgroundColor: Colors.transparent,
                        ),
                      ),
                    ],
                  );
                }

                return messageListWidget;
              },
            ),
          ),

          // ─── 4. QUICK SUGGESTION CHIPS (IF ACTIVE & KEYBOARD NOT OPEN) ───
          if (!isClosed && !isUnlinked && !isKeyboardOpen) _buildQuickSuggestionChips(),

          // ─── 5. MESSAGE INPUT BAR ────────────────────────────────────────
          _buildInputBar(isClosed),
        ],
      ),
    );
  }

  Widget _buildItemHeaderCard({bool isCompact = false}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: isCompact ? 5 : 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          // Lost Item
          Expanded(
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: isCompact ? 32 : 44,
                    height: isCompact ? 32 : 44,
                    color: const Color(0xFFFEE2E2),
                    child: (widget.currentItem?.isLost == true && widget.currentItem?.images?.isNotEmpty == true)
                        ? buildSafeImage(
                            widget.currentItem!.images!.first,
                            width: isCompact ? 32 : 44,
                            height: isCompact ? 32 : 44,
                            fit: BoxFit.cover,
                          )
                        : (widget.otherItem?.isLost == true && widget.otherItem?.images?.isNotEmpty == true)
                            ? buildSafeImage(
                                widget.otherItem!.images!.first,
                                width: isCompact ? 32 : 44,
                                height: isCompact ? 32 : 44,
                                fit: BoxFit.cover,
                              )
                            : Icon(Icons.search, color: const Color(0xFF991B1B), size: isCompact ? 16 : 20),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(color: const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(3)),
                        child: const Text('LOST', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Color(0xFF991B1B))),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.currentItem?.isLost == true ? widget.currentItem!.title : (widget.otherItem?.title ?? widget.lostItemId),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Center Icon
          Padding(
            padding: EdgeInsets.symmetric(horizontal: isCompact ? 4 : 8),
            child: Container(
              padding: EdgeInsets.all(isCompact ? 4 : 6),
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFF1F5F9)),
              child: Icon(Icons.compare_arrows, size: isCompact ? 13 : 16, color: const Color(0xFF64748B)),
            ),
          ),

          // Found Item
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(3)),
                        child: const Text('FOUND', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Color(0xFF166534))),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.currentItem?.isFound == true ? widget.currentItem!.title : (widget.otherItem?.title ?? widget.foundItemId),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: isCompact ? 32 : 44,
                    height: isCompact ? 32 : 44,
                    color: const Color(0xFFDCFCE7),
                    child: (widget.currentItem?.isFound == true && widget.currentItem?.images?.isNotEmpty == true)
                        ? buildSafeImage(
                            widget.currentItem!.images!.first,
                            width: isCompact ? 32 : 44,
                            height: isCompact ? 32 : 44,
                            fit: BoxFit.cover,
                          )
                        : (widget.otherItem?.isFound == true && widget.otherItem?.images?.isNotEmpty == true)
                            ? buildSafeImage(
                                widget.otherItem!.images!.first,
                                width: isCompact ? 32 : 44,
                                height: isCompact ? 32 : 44,
                                fit: BoxFit.cover,
                              )
                            : Icon(Icons.check_circle_outline, color: const Color(0xFF166534), size: isCompact ? 16 : 20),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContextualActionBar({bool isCompact = false}) {
    if (_isActionLoading) {
      return Container(
        padding: EdgeInsets.all(isCompact ? 6 : 12),
        color: Colors.white,
        child: const Center(
          child: SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }

    final statusLower = _currentStatus.toLowerCase();
    final isUnlinked = ['unlinked', 'rejected', 'unmatched', 'dismissed'].contains(statusLower);

    if (isUnlinked) {
      final isExplicitUnmatched = statusLower == 'unmatched';
      return Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: isCompact ? 6 : 10),
        decoration: const BoxDecoration(
          color: Color(0xFFFEF2F2),
          border: Border(bottom: BorderSide(color: Color(0xFFFECACA))),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline, size: 16, color: Color(0xFFDC2626)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isExplicitUnmatched
                    ? 'Match disconnected (Unmatched). This chatbox has ended for texting and is kept in your text icon for record.'
                    : 'This connection was unlinked because the found post was confirmed with another lost post. Your lost post has returned to Pending.',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }

    final isPotential = statusLower.contains('potential') || statusLower == 'open';
    final isMatched = statusLower == 'matched';
    final isPendingClaim = statusLower.contains('claim');
    final isDisputed = statusLower.contains('dispute');
    final hasProof = _proofImage != null && _proofImage!.isNotEmpty;

    if (isPotential) {
      return Container(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: isCompact ? 5 : 10),
        decoration: const BoxDecoration(
          color: Color(0xFFEFF6FF),
          border: Border(bottom: BorderSide(color: Color(0xFFBFDBFE))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _isFinder
                    ? 'Discuss in chat. If confirmed matched, click "Owner Found" to upload proof photo.'
                    : 'Discuss details with founder. Click "Unmatched" to disconnect if no match.',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF1E40AF), fontWeight: FontWeight.w500),
              ),
            ),
            if (!hasProof) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _handleUnmatch,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFDC2626),
                  side: const BorderSide(color: Color(0xFFFCA5A5)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Unmatched', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            ],
            if (_isFinder) ...[
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _handleHandoverWithProof,
                icon: const Icon(Icons.camera_alt_outlined, size: 14),
                label: const Text('Owner Found', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.theme.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (isMatched) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: const BoxDecoration(
          color: Color(0xFFEEF2FF),
          border: Border(bottom: BorderSide(color: Color(0xFFC7D2FE))),
        ),
        child: Row(
          children: [
            const Icon(Icons.handshake_outlined, color: Color(0xFF4338CA), size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _isFinder
                    ? 'Click "Owner Found" to take or upload proof photo for returning the item.'
                    : 'Coordinate meeting details in chat below to collect your item.',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF3730A3), fontWeight: FontWeight.w600),
              ),
            ),
            if (!hasProof) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _handleUnmatch,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFDC2626),
                  side: const BorderSide(color: Color(0xFFFCA5A5)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Unmatched', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            ],
            if (_isFinder) ...[
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _handleHandoverWithProof,
                icon: const Icon(Icons.camera_alt, size: 14),
                label: const Text('Owner Found', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4338CA),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (isPendingClaim) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: const BoxDecoration(
          color: Color(0xFFFEFCE8),
          border: Border(bottom: BorderSide(color: Color(0xFFFEF08A))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.camera_alt_outlined, color: Color(0xFF854D0E), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _isOwner
                        ? 'Founder uploaded photo proof · Select Claimed or Not below (Auto-updates to Claimed after 1 hour)'
                        : 'Photo proof uploaded · Awaiting Lost side selection (Auto-updates to Claimed after 1 hour)',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF854D0E)),
                  ),
                ),
                if (_proofImage != null)
                  TextButton(
                    onPressed: _showProofPhotoModal,
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size.zero),
                    child: const Text('View Proof', style: TextStyle(fontSize: 11, color: Color(0xFF854D0E), decoration: TextDecoration.underline)),
                  ),
              ],
            ),
            if (_isOwner) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: _handleDispute,
                    icon: const Icon(Icons.close, size: 14, color: Color(0xFFDC2626)),
                    label: const Text('Not', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFFCA5A5)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _handleConfirmClaimed,
                    icon: const Icon(Icons.check, size: 14),
                    label: const Text('Claimed', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    }

    if (isDisputed) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: const Color(0xFFFEE2E2),
        child: Row(
          children: const [
            Icon(Icons.warning_amber_rounded, color: Color(0xFF991B1B), size: 18),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Dispute Opened. Campus administration has been alerted to review this case.',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF991B1B)),
              ),
            ),
          ],
        ),
      );
    }

    if (_currentStatus == 'Closed') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: const Color(0xFFDCFCE7),
        child: Row(
          children: const [
            Icon(Icons.check_circle, color: Color(0xFF166534), size: 18),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Case Closed & Completed! Item was successfully returned and claimed.',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF166534)),
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildSystemMessageBubble(LostFoundChatMessage msg) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Column(
        children: [
          Text(
            msg.text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
          ),
          if (msg.imageUrl != null && msg.imageUrl!.isNotEmpty) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 120,
                child: buildSafeImage(msg.imageUrl!, fit: BoxFit.cover),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUserMessageBubble(LostFoundChatMessage msg, bool isMe) {
    final hasImage = msg.imageUrl != null && msg.imageUrl!.isNotEmpty;

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        constraints: const BoxConstraints(maxWidth: 290),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isMe ? widget.theme.primary : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: Radius.circular(isMe ? 12 : 2),
            bottomRight: Radius.circular(isMe ? 2 : 12),
          ),
          border: Border.all(color: isMe ? Colors.transparent : const Color(0xFFD4C9B4)),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4, offset: const Offset(0, 2)),
          ],
        ),
        child: Column(
          crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (!isMe)
              Text(
                msg.senderName,
                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
              ),
            if (hasImage) ...[
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: GestureDetector(
                  onTap: () => _showFullImageModal(msg.imageUrl!, 'Chat Photo'),
                  child: Container(
                    constraints: const BoxConstraints(maxHeight: 220, maxWidth: 260),
                    child: buildSafeImage(msg.imageUrl!, fit: BoxFit.cover),
                  ),
                ),
              ),
              const SizedBox(height: 4),
            ],
            if (msg.text.isNotEmpty && (!hasImage || msg.text != '📷 Photo attachment'))
              Text(
                msg.text,
                style: TextStyle(
                  fontSize: 13,
                  color: isMe ? Colors.white : const Color(0xFF0F1F3D),
                ),
              ),
            const SizedBox(height: 2),
            Text(
              '${msg.createdAt.hour.toString().padLeft(2, '0')}:${msg.createdAt.minute.toString().padLeft(2, '0')}',
              style: TextStyle(
                fontSize: 9.5,
                color: isMe ? Colors.white70 : const Color(0xFF94A3B8),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickSuggestionChips() {
    final suggestions = [
      'Where can we meet on campus?',
      'I can meet at Library Block A.',
      'Can you describe any unique markings?',
      'Let me know when you are free today!',
    ];

    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: suggestions.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, idx) {
          final s = suggestions[idx];
          return ActionChip(
            label: Text(s, style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
            backgroundColor: Colors.white,
            side: const BorderSide(color: Color(0xFFD4C9B4)),
            padding: EdgeInsets.zero,
            onPressed: () => _sendMessage(s),
          );
        },
      ),
    );
  }

  Widget _buildInputBar(bool isClosed) {
    final statusLower = _currentStatus.toLowerCase();
    final isUnlinked = ['unlinked', 'rejected', 'unmatched', 'dismissed'].contains(statusLower);

    if (isUnlinked) {
      final isExplicitUnmatched = statusLower == 'unmatched';
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        color: const Color(0xFFFEF2F2),
        child: Row(
          children: [
            const Icon(Icons.block, color: Color(0xFFDC2626), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isExplicitUnmatched
                    ? 'This chat has ended for texting (Unmatched). Conversation history is preserved in your text icon for record.'
                    : 'This chatbox is blocked for texting because the found post was confirmed with another lost post. Your lost post has returned to Pending.',
                style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }

    if (isClosed) {
      return Container(
        padding: const EdgeInsets.all(16),
        color: const Color(0xFFF1F5F9),
        child: const Center(
          child: Text(
            'Both Lost and Found posts are Closed (Claimed). This chatbox is blocked for texting and preserved in your text icon for record.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF64748B), fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.add_photo_alternate_outlined, color: Color(0xFF64748B)),
            tooltip: 'Send Photo',
            onPressed: _pickAndSendPhoto,
          ),
          Expanded(
            child: TextField(
              controller: _messageController,
              focusNode: _messageFocusNode,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendMessage(),
              decoration: InputDecoration(
                hintText: 'Type your message...',
                hintStyle: const TextStyle(fontSize: 13),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                filled: true,
                fillColor: const Color(0xFFFAF8F5),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            icon: Icon(Icons.send, color: widget.theme.primary),
            onPressed: () => _sendMessage(),
          ),
        ],
      ),
    );
  }
}

