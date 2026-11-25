enum UserRole { student, staff }

/// Comprehensive TAR UMT Programme Dictionary mapped from official faculties
const Map<String, String> kTarumtProgrammes = {
  // FOCS — Faculty of Computing and Information Technology
  'DFT': 'Diploma in Information Technology',
  'DCS': 'Diploma in Computer Science',
  'DIS': 'Diploma in Information Systems',
  'RSD': 'Bachelor of Information Technology (Honours) in Software Systems Development',
  'RDS': 'Bachelor of Computer Science (Honours) in Data Science',
  'RIS': 'Bachelor of Information Technology (Honours) in Information Security',
  'RST': 'Bachelor of Computer Science (Honours) in Interactive Software Technology',
  'REI': 'Bachelor of Information Systems (Honours) in Enterprise Information Systems',
  'RMM': 'Bachelor of Science (Honours) in Management Mathematics with Computing',

  // FOAS — Faculty of Applied Sciences
  'DFD': 'Diploma in Food Science',
  'DAC': 'Diploma in Aquaculture',
  'DSP': 'Diploma in Sport and Exercise Science',
  'RBS': 'Bachelor of Science (Honours) in Bioscience with Chemistry',
  'RFD': 'Bachelor of Science (Honours) in Food Science',
  'RAN': 'Bachelor of Science (Honours) in Analytical Chemistry',
  'RNT': 'Bachelor of Science (Honours) in Nutrition',
  'RSE': 'Bachelor of Science (Honours) in Sports and Exercise Science',

  // FOBE — Faculty of Built Environment
  'DQS': 'Diploma in Quantity Surveying',
  'DRE': 'Diploma in Real Estate Management',
  'DAR': 'Diploma in Architecture',
  'DCM': 'Diploma in Building / Construction Management',
  'RQS': 'Bachelor of Quantity Surveying (Honours)',
  'RRE': 'Bachelor of Real Estate Management (Honours)',
  'RCM': 'Bachelor of Construction Management and Economics (Honours)',
  'RIA': 'Bachelor of Interior Architecture (Honours)',
  'RAR': 'Bachelor of Science in Architecture (Honours)',

  // FCCI — Faculty of Communication and Creative Industries
  'DMC': 'Diploma in Mass Communication',
  'DGD': 'Diploma in Graphic Design',
  'DMD': 'Diploma in Multimedia Design',
  'DFN': 'Diploma in Fashion Design',
  'RBC': 'Bachelor of Communication (Honours) in Broadcasting',
  'RJN': 'Bachelor of Communication (Honours) in Journalism',
  'RPR': 'Bachelor of Communication (Honours) in Public Relations',
  'RAD': 'Bachelor of Communication (Honours) in Advertising',
  'RGD': 'Bachelor of Design (Honours) in Graphic Design',
  'RMD': 'Bachelor of Creative Multimedia (Honours)',

  // FSSH — Faculty of Social Science and Humanities
  'DCO': 'Diploma in Counselling',
  'DEH': 'Diploma in Hotel Management',
  'DET': 'Diploma in Tourism Management',
  'DEC': 'Diploma in Early Childhood Education',
  'RPY': 'Bachelor of Social Science (Honours) in Psychology',
  'RED': 'Bachelor of Arts (Honours) in English with Drama',
  'REE': 'Bachelor of Arts (Honours) in English with Education',
  'RHM': 'Bachelor of Hospitality Management (Honours)',
  'RTM': 'Bachelor of Tourism Management (Honours)',
  'REC': 'Bachelor of Early Childhood Education (Honours)',

  // CPUS — Centre for Pre-University Studies
  'FSP': 'Foundation in Science',
  'FAP': 'Foundation in Arts',
  'FBP': 'Foundation in Business',
  'FCP': 'Foundation in Computing',
};

class AppUser {
  final String name;
  final UserRole role;
  final String id;
  final String faculty;
  final String avatar;
  final String? email;
  final String? course;
  final int? year;
  final int? semester;
  final String? batch;
  final String? group;
  final String? permissions;

  const AppUser({
    required this.name,
    required this.role,
    required this.id,
    required this.faculty,
    required this.avatar,
    this.email,
    this.course,
    this.year,
    this.semester,
    this.batch,
    this.group,
    this.permissions,
  });

  bool get isStaff => role == UserRole.staff;
  bool get isStudent => role == UserRole.student;
  bool get isAdmin => isStaff || id.toUpperCase().startsWith('A');
  bool get hasStudentAccess => (permissions ?? '').toUpperCase().contains('STUDENT_ACCESS') || (permissions == null && isStudent);
  bool get hasStaffAccess => (permissions ?? '').toUpperCase().contains('STAFF_ACCESS') || (permissions == null && isStaff);

  /// Returns full programme title if matched, else raw course code
  String get courseTitle {
    if (course == null || course!.trim().isEmpty) return '';
    final code = course!.trim().toUpperCase();
    return kTarumtProgrammes[code] ?? code;
  }

  /// Format batch into human-readable intake (e.g. 202606 -> June 2026 Intake)
  String get batchFormatted {
    if (batch == null || batch!.trim().isEmpty) return '';
    final b = batch!.trim();
    if (b.length >= 6) {
      final y = b.substring(0, 4);
      final m = b.substring(4, 6);
      if (m == '06') return '$y June Intake';
      if (m == '11') return '$y November Intake';
      return '$y Intake $m';
    }
    return b;
  }

  /// Format Year & Semester into readable level (e.g. Year 2, Semester 1)
  String get academicLevel {
    if (year != null && semester != null) {
      return 'Year $year, Semester $semester';
    } else if (year != null) {
      return 'Year $year';
    }
    return '';
  }

  /// Compact/Short level format (e.g. Y2S1)
  String get academicLevelShort {
    if (year != null && semester != null) {
      return 'Y${year}S$semester';
    } else if (year != null) {
      return 'Y$year';
    }
    return '';
  }

  /// Combined level format with short code
  String get academicLevelWithCode {
    if (year != null && semester != null) {
      return 'Year $year, Semester $semester (Y${year}S$semester)';
    } else if (year != null) {
      return 'Year $year';
    }
    return '';
  }

  String get yearSemesterDisplay => academicLevel;

  /// Returns user initials (e.g. "Liew Je Yi" -> "LJ")
  String get initials {
    if (avatar.trim().isNotEmpty) return avatar.trim();
    if (name.trim().isNotEmpty) {
      final parts = name.trim().split(RegExp(r'\s+'));
      final ini = parts.map((p) => p.isNotEmpty ? p[0] : '').take(2).join().toUpperCase();
      if (ini.isNotEmpty) return ini;
    }
    return isStaff ? 'AS' : 'SU';
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'role': role.name,
    'id': id,
    'faculty': faculty,
    'avatar': initials,
    'email': email,
    'course': course,
    'year': year,
    'semester': semester,
    'batch': batch,
    'group': group,
    'permissions': permissions,
  };

  factory AppUser.fromJson(Map<String, dynamic> json) {
    final rawName = (json['name'] ?? json['full_name']) as String? ?? '';
    final rawRole = (json['role'] == 'staff' || ((json['user_id'] ?? json['id'] ?? '')?.toString().toUpperCase().startsWith('S') ?? false))
        ? UserRole.staff
        : UserRole.student;

    String avatarStr = (json['avatar'] as String?)?.trim() ?? '';
    if (avatarStr.isEmpty && rawName.isNotEmpty) {
      final parts = rawName.trim().split(RegExp(r'\s+'));
      avatarStr = parts.map((p) => p.isNotEmpty ? p[0] : '').take(2).join().toUpperCase();
    }
    if (avatarStr.isEmpty) {
      avatarStr = rawRole == UserRole.staff ? 'AS' : 'SU';
    }

    return AppUser(
      name: rawName,
      role: rawRole,
      id: (json['id'] ?? json['user_id'] ?? json['student_id'] ?? json['staff_id'])?.toString() ?? '',
      faculty: (json['faculty'] ?? json['department'])?.toString() ?? '',
      avatar: avatarStr,
      email: json['email'] as String?,
      course: json['course'] as String?,
      year: json['year'] is int ? json['year'] as int : int.tryParse(json['year']?.toString() ?? ''),
      semester: json['semester'] is int ? json['semester'] as int : int.tryParse(json['semester']?.toString() ?? ''),
      batch: json['batch'] as String?,
      group: json['group'] as String?,
      permissions: json['permissions'] as String?,
    );
  }
}
