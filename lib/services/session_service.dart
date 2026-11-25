import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/firebase_user_service.dart';

/// Service managing persistent user login session across app restarts and task-swipes.
/// User stays logged in for 1 week (7 days) unless manually logged out.
class SessionService {
  static const String _fileName = 'tarumt_user_session.json';
  static const int kSessionDurationDays = 7;
  static const MethodChannel _nativeChannel =
      MethodChannel('tarc.edu.my.tarumt_portal_1/replacement_notifications');

  static Future<List<File>> _getAllSessionFiles() async {
    final files = <File>[];
    try {
      final docDir = await getApplicationDocumentsDirectory();
      files.add(File('${docDir.path}/$_fileName'));
    } catch (_) {}
    try {
      final supDir = await getApplicationSupportDirectory();
      files.add(File('${supDir.path}/$_fileName'));
    } catch (_) {}
    try {
      final tempDir = await getTemporaryDirectory();
      files.add(File('${tempDir.path}/$_fileName'));
    } catch (_) {}
    return files;
  }

  /// Save current user session with an expiration timestamp 7 days (1 week) from now.
  static Future<void> saveUserSession(AppUser user) async {
    final now = DateTime.now();
    final expiresAt = now.add(const Duration(days: kSessionDurationDays));
    final userJson = jsonEncode(user.toJson());

    // 1. PRIMARY: Save to native Android SharedPreferences (synchronous commit to disk, 100% swipe-proof)
    try {
      if (!kIsWeb && Platform.isAndroid) {
        await _nativeChannel.invokeMethod('saveSession', {
          'user_json': userJson,
          'expires_at': expiresAt.millisecondsSinceEpoch,
        });
        debugPrint('💾 [SessionService] Saved to Android SharedPreferences for ${user.id} (${user.name})');
      }
    } catch (e) {
      debugPrint('[SessionService] Native save notice: $e');
    }

    // 2. SECONDARY: Write to local JSON files across all app directories
    try {
      final files = await _getAllSessionFiles();
      final data = {
        'user': user.toJson(),
        'saved_at': now.toIso8601String(),
        'expires_at': expiresAt.toIso8601String(),
      };
      final jsonStr = jsonEncode(data);
      for (final file in files) {
        try {
          await file.writeAsString(jsonStr, flush: true);
          debugPrint('💾 [SessionService] Saved to file storage at ${file.path}');
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[SessionService] File save notice: $e');
    }
  }

  /// Load persisted user session. If expired (> 7 days) or invalid, returns null.
  static Future<AppUser?> loadUserSession() async {
    // 1. PRIMARY: Try native Android SharedPreferences
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final res = await _nativeChannel.invokeMapMethod<String, dynamic>('loadSession');
        if (res != null && res['user_json'] != null) {
          final userJson = res['user_json'] as String;
          final userMap = jsonDecode(userJson) as Map<String, dynamic>;
          final user = AppUser.fromJson(userMap);
          debugPrint('✅ [SessionService] Restored session from Android SharedPreferences for ${user.id} (${user.name})');
          return user;
        }
      }
    } catch (e) {
      debugPrint('[SessionService] Native load notice: $e');
    }

    // 2. SECONDARY: Try local JSON files across storage dirs
    try {
      final files = await _getAllSessionFiles();
      for (final file in files) {
        if (await file.exists()) {
          final content = await file.readAsString();
          if (content.trim().isNotEmpty) {
            final data = jsonDecode(content) as Map<String, dynamic>;
            final expiresAtStr = data['expires_at'] as String?;
            if (expiresAtStr != null) {
              final expiresAt = DateTime.tryParse(expiresAtStr);
              if (expiresAt != null && DateTime.now().isAfter(expiresAt)) {
                debugPrint('⏰ [SessionService] File session expired. Clearing.');
                await clearUserSession();
                return null;
              }
            }
            final userMap = data['user'] as Map<String, dynamic>?;
            if (userMap != null) {
              final user = AppUser.fromJson(userMap);
              debugPrint('✅ [SessionService] Restored session from file for ${user.id} (${user.name})');
              // Re-save to native SharedPreferences in case it was reinstalled or cleared
              saveUserSession(user);
              return user;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[SessionService] File load notice: $e');
    }

    // 3. TERTIARY: Check active Firebase Auth session
    try {
      final fbUser = FirebaseAuth.instance.currentUser;
      if (fbUser != null && fbUser.email != null) {
        final email = fbUser.email!.trim();
        final idPart = email.split('@').first.toUpperCase();
        debugPrint('🔍 [SessionService] Found active Firebase Auth account: $email (ID: $idPart). Restoring...');

        Map<String, dynamic>? profile = await FirebaseUserService.getFirestoreProfile(
          userId: idPart,
          firebaseUser: fbUser,
        );
        profile ??= await ApiService.getUserProfile(idPart);
        profile ??= await ApiService.getUserProfile(email);

        // Dynamically use the database primary key user_id for any student or staff
        final realId = (profile?['user_id'] ?? profile?['id'])?.toString() ?? idPart;
        final isStaff = realId.startsWith('S') || realId.startsWith('A');
        final role = isStaff ? UserRole.staff : UserRole.student;
        final name = profile?['name']?.toString() ?? (isStaff ? 'Staff $realId' : 'Student $realId');
        final faculty = profile?['department']?.toString() ?? (isStaff ? 'Department of Computer Science' : 'Faculty of Computing and Information Technology');
        final course = profile?['course']?.toString();
        final year = profile?['year'] != null ? int.tryParse(profile!['year'].toString()) : null;
        final semester = profile?['semester'] != null ? int.tryParse(profile!['semester'].toString()) : null;
        final batch = profile?['batch']?.toString();
        final group = profile?['group']?.toString();
        final permissions = profile?['permissions']?.toString() ?? (isStaff ? 'STAFF_ACCESS' : 'STUDENT_ACCESS');

        final parts = name.trim().split(RegExp(r'\s+'));
        final initials = parts.map((p) => p.isNotEmpty ? p[0] : '').take(2).join().toUpperCase();

        final restoredUser = AppUser(
          name: name,
          role: role,
          id: realId,
          faculty: faculty,
          avatar: initials.isNotEmpty ? initials : (isStaff ? 'AS' : 'SU'),
          email: email,
          course: course,
          year: year,
          semester: semester,
          batch: batch,
          group: group,
          permissions: permissions,
        );

        await saveUserSession(restoredUser);
        debugPrint('✅ [SessionService] Restored and re-persisted user via FirebaseAuth: ${restoredUser.id}');
        return restoredUser;
      }
    } catch (e) {
      debugPrint('[SessionService] FirebaseAuth fallback notice: $e');
    }

    return null;
  }

  /// Clear the persisted session (called on user logout).
  static Future<void> clearUserSession() async {
    try {
      if (!kIsWeb && Platform.isAndroid) {
        await _nativeChannel.invokeMethod('clearSession');
      }
    } catch (_) {}

    try {
      final files = await _getAllSessionFiles();
      for (final file in files) {
        if (await file.exists()) {
          await file.delete();
        }
      }
    } catch (_) {}

    debugPrint('🗑️ [SessionService] Persisted user session cleared across all stores.');
  }
}
