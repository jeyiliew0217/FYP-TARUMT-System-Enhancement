import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:tarumt_portal_1/models/app_user.dart';
import 'package:tarumt_portal_1/services/api_service.dart';
import 'package:tarumt_portal_1/services/firebase_user_service.dart';
import 'package:tarumt_portal_1/services/session_service.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';

class LoginScreen extends StatefulWidget {
  final ValueChanged<AppUser> onLogin;

  const LoginScreen({super.key, required this.onLogin});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  UserRole _role = UserRole.student;
  final TextEditingController _idController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  String _idError = '';
  String _error = '';
  bool _isLoading = false;
  bool _isPasswordVisible = false;

  @override
  void dispose() {
    _idController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _onIdChanged(String val) {
    if (_role == UserRole.student) {
      final digits = val.replaceAll(RegExp(r'[^\d]'), '');
      final clamped = digits.length > 7 ? digits.substring(0, 7) : digits;
      if (val != clamped) {
        _idController.text = clamped;
        _idController.selection = TextSelection.fromPosition(
          TextPosition(offset: _idController.text.length),
        );
      }
    } else {
      // Staff ID format: 'S' is permanently fixed + up to 4 digits (SXXXX, e.g. S0001)
      final digits = val.replaceAll(RegExp(r'[^\d]'), '');
      final clampedDigits = digits.length > 4 ? digits.substring(0, 4) : digits;
      final fixedStaffId = 'S$clampedDigits';
      if (val != fixedStaffId) {
        _idController.text = fixedStaffId;
        _idController.selection = TextSelection.fromPosition(
          TextPosition(offset: _idController.text.length),
        );
      }
    }
    setState(() {
      _idError = '';
      _error = '';
    });
  }

  Future<void> _handleSubmit() async {
    final id = _idController.text.trim().toUpperCase();
    final password = _passwordController.text.trim();

    if (id.isEmpty) {
      setState(() {
        _idError = _role == UserRole.student ? 'Please enter your Student ID' : 'Please enter your Staff ID';
      });
      return;
    }

    if (_role == UserRole.student) {
      if (RegExp(r'^S\d{4}$').hasMatch(id)) {
        setState(() {
          _error = "Access denied. Student portal only allows users with 'STUDENT_ACCESS' permission.";
        });
        return;
      }
      if (!RegExp(r'^\d{7}$').hasMatch(id)) {
        setState(() {
          _idError = 'Student ID must be exactly 7 digits (e.g. 2506001)';
        });
        return;
      }
    } else {
      if (RegExp(r'^\d{7}$').hasMatch(id)) {
        setState(() {
          _error = "Access denied. Staff portal only allows users with 'STAFF_ACCESS' permission.";
        });
        return;
      }
      if (!RegExp(r'^S\d{4}$').hasMatch(id)) {
        setState(() {
          _idError = 'Staff ID must be in format S0001';
        });
        return;
      }
    }

    if (password.isEmpty) {
      setState(() {
        _error = 'Please enter your password.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _error = '';
    });

    try {
      // 1. Resolve registered email and permissions from MySQL/RDS
      final initialDbProfile = await ApiService.getUserProfile(id);
      if (initialDbProfile != null) {
        final dbPerm = (initialDbProfile['permissions'] ?? '').toString().toUpperCase();
        if (_role == UserRole.student && dbPerm.isNotEmpty && !dbPerm.contains('STUDENT_ACCESS')) {
          if (mounted) {
            setState(() {
              _error = "Access denied. Student portal only allows users with 'STUDENT_ACCESS' permission.";
              _isLoading = false;
            });
          }
          return;
        }
        if (_role == UserRole.staff && dbPerm.isNotEmpty && !dbPerm.contains('STAFF_ACCESS')) {
          if (mounted) {
            setState(() {
              _error = "Access denied. Staff portal only allows users with 'STAFF_ACCESS' permission.";
              _isLoading = false;
            });
          }
          return;
        }
      }

      final targetEmail = FirebaseUserService.resolveEmail(
        id,
        dbEmail: initialDbProfile?['email'] as String?,
      );

      // 2. Attempt Firebase Authentication (required by Firestore rules)
      UserCredential? credential;
      try {
        credential = await FirebaseUserService.signInWithFirebase(
          email: targetEmail,
          password: password,
        );
      } on FirebaseAuthException catch (fae) {
        debugPrint('Firebase Auth notice: ${fae.code} - ${fae.message}');
        if (fae.code == 'invalid-credential' || fae.code == 'wrong-password') {
          if (mounted) {
            setState(() {
              _error = 'Incorrect password. Please enter the valid password.';
              _isLoading = false;
            });
          }
          return;
        } else if (fae.code == 'user-not-found') {
          if (mounted) {
            setState(() {
              _error = 'Account for $targetEmail not found in Firebase Authentication.';
              _isLoading = false;
            });
          }
          return;
        } else if (fae.code == 'too-many-requests') {
          if (mounted) {
            setState(() {
              _error = 'Too many failed login attempts for $targetEmail. Please try again later.';
              _isLoading = false;
            });
          }
          return;
        }
      } catch (e) {
        debugPrint('Firebase Auth general notice: $e');
      }

      // 3. Fetch user profile from Firestore `users` collection (authenticated)
      Map<String, dynamic>? userProfile;
      if (credential != null && credential.user != null) {
        userProfile = await FirebaseUserService.getFirestoreProfile(
          userId: id,
          firebaseUser: credential.user,
        );

        // If profile not yet in Firestore or missing fields, auto-sync from MySQL
        if (initialDbProfile != null) {
          await FirebaseUserService.syncUserProfileToFirestore(
            userId: id,
            firebaseUser: credential.user!,
            dbProfile: initialDbProfile,
          );
        }
      }

      // 4. Fallback to MySQL API if Firestore is empty or offline
      userProfile ??= initialDbProfile;

      String name = '';
      String faculty = '';
      String? email;
      String? course;
      int? year;
      int? semester;
      String? batch;
      String? group;
      String permissions = _role == UserRole.student ? 'STUDENT_ACCESS' : 'STAFF_ACCESS';

      if (userProfile != null) {
        final rawPerm = userProfile['permissions'];
        if (rawPerm != null) {
          if (rawPerm is List) {
            permissions = rawPerm.map((e) => e.toString().toUpperCase()).join(',');
          } else {
            permissions = rawPerm.toString().toUpperCase();
          }
        }
        if (_role == UserRole.student && permissions.isNotEmpty && !permissions.contains('STUDENT_ACCESS')) {
          await FirebaseUserService.signOut();
          if (mounted) {
            setState(() {
              _error = "Access denied. Student portal only allows users with 'STUDENT_ACCESS' permission.";
              _isLoading = false;
            });
          }
          return;
        }
        if (_role == UserRole.staff && permissions.isNotEmpty && !permissions.contains('STAFF_ACCESS')) {
          await FirebaseUserService.signOut();
          if (mounted) {
            setState(() {
              _error = "Access denied. Staff portal only allows users with 'STAFF_ACCESS' permission.";
              _isLoading = false;
            });
          }
          return;
        }

        name = userProfile['name'] as String? ?? '';
        faculty = userProfile['department'] as String? ?? '';
        email = userProfile['email'] as String?;
        course = userProfile['course'] as String?;
        if (userProfile['year'] != null) {
          year = int.tryParse(userProfile['year'].toString());
        }
        if (userProfile['semester'] != null) {
          semester = int.tryParse(userProfile['semester'].toString());
        }
        batch = userProfile['batch'] as String?;
        group = userProfile['group'] as String?;
      }

      if (name.isEmpty) {
        if (_role == UserRole.student) {
          name = id == '2409001' ? 'Student User' : 'Student $id';
          faculty = 'Faculty of Computing and Information Technology';
        } else {
          name = id == 'S0001' ? 'Academic Staff' : 'Lecturer $id';
          faculty = 'Department of Computer Science';
        }
      }

      // Default fallback details for standard demo profiles if not set
      if (_role == UserRole.student) {
        email ??= (id == '2409001' ? 'student@tarumt.edu.my' : '$id@student.tarumt.edu.my');
        if (id == '2409001') {
          course ??= 'RSD';
          year ??= 2;
          semester ??= 1;
          batch ??= '202506';
          group ??= 'Group 1';
        }
      } else {
        email ??= (id == 'S0001' ? 'staff@tarumt.edu.my' : '$id@tarumt.edu.my');
        if (id == 'S0001') {
          course ??= 'RSD';
        }
      }

      final parts = name.trim().split(RegExp(r'\s+'));
      final initials = parts.map((p) => p.isNotEmpty ? p[0] : '').take(2).join().toUpperCase();
      final resolvedUserId = (userProfile?['user_id'] ?? userProfile?['id'])?.toString() ?? id;

      final user = AppUser(
        name: name,
        role: _role,
        id: resolvedUserId,
        faculty: faculty.isNotEmpty ? faculty : (_role == UserRole.student ? 'Faculty of Computing and Information Technology' : 'Department of Computer Science'),
        avatar: initials.isNotEmpty ? initials : (_role == UserRole.student ? 'SU' : 'AS'),
        email: email,
        course: course,
        year: year,
        semester: semester,
        batch: batch,
        group: group,
        permissions: permissions,
      );

      // Ensure session is saved to Android SharedPreferences & file before transitioning
      await SessionService.saveUserSession(user);

      if (mounted) {
        widget.onLogin(user);
      }
    } catch (e) {
      debugPrint('Sign in error: $e');
      if (mounted) {
        setState(() {
          _error = 'Sign in failed. Please check your credentials or network connection.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    final currentId = _idController.text.trim();
    String initialEmail = '';
    if (currentId.isNotEmpty) {
      final profile = await ApiService.getUserProfile(currentId);
      initialEmail = FirebaseUserService.resolveEmail(
        currentId,
        dbEmail: profile?['email'] as String?,
      );
    }

    if (!mounted) return;
    final emailController = TextEditingController(text: initialEmail);
    String dialogError = '';
    bool isSending = false;
    bool isSuccess = false;

    await showDialog(
      context: context,
      builder: (ctx) {
        final theme = _role == UserRole.student
            ? AppThemes.studentTheme
            : AppThemes.staffTheme;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Dialog(
              backgroundColor: const Color(0xFFFBF8F2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 26),
                  child: isSuccess
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // TARUMT Logo with Verified Check Badge
                            Center(
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    width: 76,
                                    height: 76,
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.08),
                                          blurRadius: 16,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Image.asset(
                                      'assets/TARUMT.png',
                                      fit: BoxFit.contain,
                                      errorBuilder: (context, error, stackTrace) =>
                                          Icon(Icons.school, size: 40, color: theme.primary),
                                    ),
                                  ),
                                  Positioned(
                                    bottom: -2,
                                    right: -2,
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: const BoxDecoration(
                                        color: Colors.white,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.check_circle,
                                        color: Color(0xFF16A34A),
                                        size: 26,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            const Text(
                              'Verification Email Sent!',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F1F3D),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'TAR UMT AUTHENTICATION SYSTEM',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                                color: theme.primary,
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(height: 16),
                            // Target Email Box
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(
                                      Icons.mark_email_read_outlined,
                                      color: Color(0xFF2563EB),
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Sent to inbox:',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                        Text(
                                          emailController.text.trim(),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF0F1F3D),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFBBF7D0),
                                  width: 1,
                                ),
                              ),
                              child: const Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.info_outline,
                                    color: Color(0xFF16A34A),
                                    size: 18,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Please check your Gmail inbox (and Spam/Junk folder if not received in 1 minute). Click the link inside to set your new password.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF166534),
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 22),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: () => Navigator.of(ctx).pop(),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.primary,
                                  foregroundColor: const Color(0xFFF5F0E8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  elevation: 0,
                                ),
                                child: const Text(
                                  'Back to Login',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Header with TARUMT Crest Logo
                            Row(
                              children: [
                                Container(
                                  width: 50,
                                  height: 50,
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                      width: 1,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.04),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Image.asset(
                                    'assets/TARUMT.png',
                                    fit: BoxFit.contain,
                                    errorBuilder: (context, error, stackTrace) =>
                                        Icon(Icons.school, size: 28, color: theme.primary),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            'TAR UMT',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                              color: theme.primary,
                                              letterSpacing: 0.8,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: theme.primary.withValues(alpha: 0.1),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              _role == UserRole.student ? 'STUDENT' : 'STAFF',
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w700,
                                                color: theme.primary,
                                                letterSpacing: 0.8,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      const Text(
                                        'Password Recovery',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF0F1F3D),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            // Informational Notice Banner
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                  width: 1,
                                ),
                              ),
                              child: const Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.shield_outlined,
                                    color: Color(0xFF475569),
                                    size: 18,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Enter your registered TAR UMT or Gmail address. A secure authentication link will be sent to verify your identity and reset your password.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF475569),
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            const Text(
                              'REGISTERED EMAIL ADDRESS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                                letterSpacing: 1,
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: emailController,
                              keyboardType: TextInputType.emailAddress,
                              style: const TextStyle(
                                fontSize: 14,
                                color: Color(0xFF0F1F3D),
                              ),
                              decoration: InputDecoration(
                                hintText: 'e.g. name@student.tarc.edu.my or gmail.com',
                                hintStyle: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 13,
                                ),
                                prefixIcon: Icon(
                                  Icons.alternate_email_rounded,
                                  size: 18,
                                  color: theme.primary,
                                ),
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 14,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFD4C9B4),
                                    width: 1.5,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFD4C9B4),
                                    width: 1.5,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                    color: theme.primary,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                            if (dialogError.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFFECACA)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.error_outline, size: 16, color: Color(0xFFDC2626)),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        dialogError,
                                        style: const TextStyle(
                                          color: Color(0xFFB91C1C),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 22),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: isSending ? null : () => Navigator.of(ctx).pop(),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF64748B),
                                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      padding: const EdgeInsets.symmetric(vertical: 13),
                                    ),
                                    child: const Text('Cancel'),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: isSending
                                        ? null
                                        : () async {
                                            final email = emailController.text.trim();
                                            if (email.isEmpty || !email.contains('@')) {
                                              setDialogState(() {
                                                dialogError = 'Please enter a valid email address.';
                                              });
                                              return;
                                            }
                                            setDialogState(() {
                                              isSending = true;
                                              dialogError = '';
                                            });
                                            try {
                                              await FirebaseUserService.sendPasswordResetEmail(email);
                                              setDialogState(() {
                                                isSending = false;
                                                isSuccess = true;
                                              });
                                            } on FirebaseAuthException catch (fe) {
                                              setDialogState(() {
                                                isSending = false;
                                                if (fe.code == 'user-not-found') {
                                                  dialogError = 'No Firebase account found with this email.';
                                                } else if (fe.code == 'invalid-email') {
                                                  dialogError = 'The email address format is invalid.';
                                                } else {
                                                  dialogError = fe.message ?? 'Failed to send reset email.';
                                                }
                                              });
                                            } catch (e) {
                                              setDialogState(() {
                                                isSending = false;
                                                dialogError = 'Error: $e';
                                              });
                                            }
                                          },
                                    icon: isSending
                                        ? const SizedBox.shrink()
                                        : const Icon(Icons.send_rounded, size: 16),
                                    label: isSending
                                        ? const SizedBox(
                                            height: 18,
                                            width: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                            ),
                                          )
                                        : const Text(
                                            'Send Link',
                                            style: TextStyle(fontWeight: FontWeight.w600),
                                          ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: theme.primary,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      padding: const EdgeInsets.symmetric(vertical: 13),
                                      elevation: 0,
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
        );
      },
    );
  }

  void _showServerConfigDialog() {
    final hostController = TextEditingController(
      text: ApiService.customHost ?? '',
    );
    String statusMsg = 'Current: ${ApiService.baseUrl}';
    bool isTesting = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.dns, color: Color(0xFF1E3A8A)),
                SizedBox(width: 8),
                Text('Server Connection', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Connected to PC Apache & MySQL backend. For USB cable, ensure adb reverse is active.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: hostController,
                  decoration: InputDecoration(
                    labelText: 'Custom Host (Optional)',
                    hintText: 'e.g. 127.0.0.1:8080 or 10.120.81.158',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  statusMsg,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF2563EB), fontFamily: 'monospace'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: isTesting
                    ? null
                    : () async {
                        setDlgState(() {
                          isTesting = true;
                          statusMsg = 'Testing connection...';
                        });
                        if (hostController.text.trim().isNotEmpty) {
                          ApiService.customHost = hostController.text.trim();
                        } else {
                          ApiService.customHost = null;
                          await ApiService.autoDetectHost();
                        }
                        final res = await ApiService.testConnection();
                        setDlgState(() {
                          isTesting = false;
                          if (res['status'] == 'success') {
                            statusMsg = 'Connected: ${ApiService.baseUrl}';
                          } else {
                            statusMsg = 'Error: ${res['message']}';
                          }
                        });
                      },
                child: isTesting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Test Connection'),
              ),
              ElevatedButton(
                onPressed: () {
                  final txt = hostController.text.trim();
                  ApiService.customHost = txt.isNotEmpty ? txt : null;
                  Navigator.of(ctx).pop();
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = _role == UserRole.student
        ? AppThemes.studentTheme
        : AppThemes.staffTheme;

    return Scaffold(
      body: Stack(
        children: [
          // Background Gradient
          Container(
            width: double.infinity,
            height: double.infinity,
            decoration: BoxDecoration(gradient: theme.gradient),
          ),

          // Top-right Server Connection Settings Button
          Positioned(
            top: 12,
            right: 12,
            child: SafeArea(
              child: IconButton(
                icon: const Icon(Icons.dns_outlined, color: Colors.white70, size: 22),
                tooltip: 'Server Connection',
                onPressed: _showServerConfigDialog,
              ),
            ),
          ),

          // Concentric Decorative Background Circles from Figma AI
          Positioned(
            top: -120,
            right: -120,
            child: IgnorePointer(
              child: Container(
                width: 480,
                height: 480,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 1,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: -60,
            right: -60,
            child: IgnorePointer(
              child: Container(
                width: 360,
                height: 360,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 1,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -80,
            left: -80,
            child: IgnorePointer(
              child: Container(
                width: 320,
                height: 320,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                    width: 1,
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Header Logo & Branding
                      Image.asset(
                        'assets/TARUMT.png',
                        width: 110,
                        height: 110,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) => const Icon(
                          Icons.school,
                          size: 80,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'TARUMT',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFF5F0E8),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'STUDENT & STAFF PORTAL',
                        style: TextStyle(
                          color: const Color(0xFFF5F0E8).withValues(alpha: 0.6),
                          fontSize: 12,
                          letterSpacing: 1.2,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 32),

                      // Login Card
                      Container(
                        padding: const EdgeInsets.all(32),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F0E8),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black38,
                              blurRadius: 40,
                              offset: Offset(0, 20),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Role Switcher Tabs
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEDE6D6),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _buildRoleButton(
                                      label: 'Student',
                                      role: UserRole.student,
                                      activeColor: const Color(0xFF1D4ED8),
                                    ),
                                  ),
                                  Expanded(
                                    child: _buildRoleButton(
                                      label: 'Staff',
                                      role: UserRole.staff,
                                      activeColor: const Color(0xFFB91C1C),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 24),

                            // ID Input
                            Text(
                              _role == UserRole.student
                                  ? 'STUDENT ID (7 DIGITS)'
                                  : 'STAFF ID (E.G. S0001)',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                                letterSpacing: 1,
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _idController,
                              keyboardType: TextInputType.number,
                              maxLength: _role == UserRole.student ? 7 : 5,
                              textAlign: TextAlign.center,
                              onChanged: _onIdChanged,
                              onTap: () {
                                if (_role == UserRole.staff && !_idController.text.startsWith('S')) {
                                  _idController.text = 'S';
                                  _idController.selection = const TextSelection.collapsed(offset: 1);
                                }
                              },
                              style: const TextStyle(
                                fontSize: 18,
                                letterSpacing: 4,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0F1F3D),
                                fontFamily: 'monospace',
                              ),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: _role == UserRole.student
                                    ? '2409001'
                                    : 'S0001',
                                hintStyle: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  letterSpacing: 2,
                                ),
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 16,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                    color: _idError.isNotEmpty
                                        ? const Color(0xFFFCA5A5)
                                        : const Color(0xFFD4C9B4),
                                    width: 1.5,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                    color: _idError.isNotEmpty
                                        ? const Color(0xFFFCA5A5)
                                        : const Color(0xFFD4C9B4),
                                    width: 1.5,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                    color: _idError.isNotEmpty
                                        ? const Color(0xFFB91C1C)
                                        : theme.primary,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                            if (_idError.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                _idError,
                                style: const TextStyle(
                                  color: Color(0xFF991B1B),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),

                            // Password Input
                            const Text(
                              'PASSWORD',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                                letterSpacing: 1,
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _passwordController,
                              obscureText: !_isPasswordVisible,
                              onChanged: (val) {
                                setState(() {
                                  _error = '';
                                });
                              },
                              style: const TextStyle(
                                fontSize: 15,
                                color: Color(0xFF0F1F3D),
                              ),
                              decoration: InputDecoration(
                                hintText: '••••••••',
                                hintStyle: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                ),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _isPasswordVisible
                                        ? Icons.visibility
                                        : Icons.visibility_off,
                                    color: const Color(0xFF64748B),
                                    size: 20,
                                  ),
                                  tooltip: _isPasswordVisible
                                      ? 'Hide password'
                                      : 'Show password',
                                  onPressed: () {
                                    setState(() {
                                      _isPasswordVisible = !_isPasswordVisible;
                                    });
                                  },
                                ),
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 16,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFD4C9B4),
                                    width: 1.5,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFD4C9B4),
                                    width: 1.5,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                    color: theme.primary,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),

                            // Forgot Password Link
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _showForgotPasswordDialog,
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 2,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  'Forgot Password?',
                                  style: TextStyle(
                                    color: theme.primary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),

                            if (_error.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                _error,
                                style: const TextStyle(
                                  color: Color(0xFF991B1B),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                            const SizedBox(height: 24),

                            // Submit Button
                            ElevatedButton(
                              onPressed: _isLoading ? null : _handleSubmit,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: theme.primary,
                                foregroundColor: const Color(0xFFF5F0E8),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                elevation: 0,
                              ),
                              child: _isLoading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                      ),
                                    )
                                  : const Text(
                                      'Sign in',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        '© 2026 TARUMT. All rights reserved.',
                        style: TextStyle(
                          color: const Color(0xFFF5F0E8).withValues(alpha: 0.35),
                          fontSize: 11,
                          fontFamily: 'monospace',
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleButton({
    required String label,
    required UserRole role,
    required Color activeColor,
  }) {
    final isSelected = _role == role;
    return GestureDetector(
      onTap: () {
        setState(() {
          _role = role;
          _error = '';
          _idError = '';
          if (role == UserRole.staff) {
            _idController.text = 'S';
            _idController.selection = const TextSelection.collapsed(offset: 1);
          } else {
            _idController.clear();
          }
          _passwordController.clear();
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: isSelected ? const Color(0xFFF5F0E8) : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }
}
