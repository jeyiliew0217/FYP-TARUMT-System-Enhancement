import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class FirebaseUserService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Known institutional emails mapped to user IDs
  static const Map<String, String> _knownEmails = {
    '2409001': 'student@tarumt.edu.my',
    '2409002': 'liewjy-wm23@student.tarc.edu.my',
    '2609002': 'tanwm@student.tarumt.edu.my',
    '2609003': 'chloew@student.tarumt.edu.my',
    '2609004': 'leejh@student.tarumt.edu.my',
    '2609005': 'wernisleong05@gmail.com',
    'S0001': 'staff@tarumt.edu.my',
    'S0002': 'sarah.lim@tarumt.edu.my',
    'S0003': 'jeyiliew0217@gmail.com',
    'A0001': 'yyleong-wm23@student.tarc.edu.my',
    'A0002': 'admin@tarumt.edu.my',
  };

  /// Resolve student/staff ID into institutional email for Firebase Auth
  static String resolveEmail(String idOrEmail, {String? dbEmail}) {
    final clean = idOrEmail.trim();
    if (clean.contains('@')) return clean;
    if (dbEmail != null && dbEmail.isNotEmpty) return dbEmail;
    if (_knownEmails.containsKey(clean)) return _knownEmails[clean]!;
    if (RegExp(r'^S\d{4}$', caseSensitive: false).hasMatch(clean)) {
      return '$clean@tarumt.edu.my'.toLowerCase();
    }
    return '$clean@student.tarumt.edu.my';
  }

  /// Sign in with Firebase Authentication (Email & Password)
  static Future<UserCredential?> signInWithFirebase({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password.trim(),
      );
      return credential;
    } catch (e) {
      debugPrint('Firebase Auth signIn notice: $e');
      rethrow;
    }
  }

  /// Sign out from Firebase
  static Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (e) {
      debugPrint('Firebase Auth signOut notice: $e');
    }
  }

  /// Ensure user profile exists in Firestore `users` collection matching schema
  static Future<void> syncUserProfileToFirestore({
    required String userId,
    required User firebaseUser,
    required Map<String, dynamic> dbProfile,
  }) async {
    try {
      final now = DateTime.now().toString().substring(0, 19);
      final rawRole = dbProfile['role']?.toString() ??
          (userId.toUpperCase().startsWith('S') ? 'Staff' : 'Student');
      final role = rawRole.isNotEmpty
          ? rawRole[0].toUpperCase() + rawRole.substring(1).toLowerCase()
          : 'Student';
      final permissions = role.toLowerCase() == 'staff'
          ? 'STAFF_ACCESS'
          : 'STUDENT_ACCESS';

      final userDoc = <String, dynamic>{
        'id': userId,
        'user_id': userId,
        'role_id': userId,
        'name': dbProfile['name'] ?? '',
        'email': dbProfile['email'] ?? firebaseUser.email ?? '',
        'firebase_uid': firebaseUser.uid,
        'role': role,
        'department': dbProfile['department'] ?? 'Faculty of Computing and Information Technology',
        'course': dbProfile['course'] ?? 'RSD',
        'year': dbProfile['year'] != null ? int.tryParse(dbProfile['year'].toString()) : null,
        'semester': dbProfile['semester'] != null ? int.tryParse(dbProfile['semester'].toString()) : null,
        'batch': dbProfile['batch'],
        'group': dbProfile['group'],
        'permissions': permissions,
        'status': dbProfile['status'] ?? 'active',
        'created_at': dbProfile['created_at'] ?? now,
        'updated_at': now,
      };

      await _firestore.collection('users').doc(userId).set(userDoc, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Firestore syncUserProfileToFirestore notice: $e');
    }
  }

  /// Send password reset verification email via Firebase Authentication
  static Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } catch (e) {
      debugPrint('Firebase Auth sendPasswordResetEmail notice: $e');
      rethrow;
    }
  }

  /// Fetch user profile from Firestore `users` collection.
  /// Complies with security rules by querying:
  /// 1. Document ID = cleanId (e.g. '2409001')
  /// 2. Document ID = authUid (Firebase UID)
  /// 3. Querying where firebase_uid == authUid
  /// 4. Querying where email == authEmail
  static Future<Map<String, dynamic>?> getFirestoreProfile({
    required String userId,
    User? firebaseUser,
  }) async {
    try {
      final cleanId = userId.trim();
      final currentUser = firebaseUser ?? _auth.currentUser;
      final authUid = currentUser?.uid;
      final authEmail = currentUser?.email;

      // 1. Try Document ID = userId (e.g. users/2409001)
      try {
        final docSnap = await _firestore.collection('users').doc(cleanId).get();
        if (docSnap.exists && docSnap.data() != null) {
          return docSnap.data()!;
        }
      } catch (e) {
        debugPrint('Direct doc lookup error: $e');
      }

      // 2. Try Document ID = authUid (Firebase UID)
      if (authUid != null) {
        try {
          final docSnap = await _firestore.collection('users').doc(authUid).get();
          if (docSnap.exists && docSnap.data() != null) {
            return docSnap.data()!;
          }
        } catch (e) {
          debugPrint('UID doc lookup error: $e');
        }

        // 3. Query where firebase_uid == authUid
        try {
          final queryByUid = await _firestore
              .collection('users')
              .where('firebase_uid', isEqualTo: authUid)
              .limit(1)
              .get();
          if (queryByUid.docs.isNotEmpty) {
            return queryByUid.docs.first.data();
          }
        } catch (e) {
          debugPrint('firebase_uid query error: $e');
        }
      }

      // 4. Query where email == authEmail
      if (authEmail != null) {
        try {
          final queryByEmail = await _firestore
              .collection('users')
              .where('email', isEqualTo: authEmail)
              .limit(1)
              .get();
          if (queryByEmail.docs.isNotEmpty) {
            return queryByEmail.docs.first.data();
          }
        } catch (e) {
          debugPrint('email query error: $e');
        }
      }
    } catch (e) {
      debugPrint('Firestore getFirestoreProfile error: $e');
    }
    return null;
  }
}

