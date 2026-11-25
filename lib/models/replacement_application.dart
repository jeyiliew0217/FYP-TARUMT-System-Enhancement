class ReplacementApplication {
  final String id;
  final String? slotId;
  final int? weekNumber;
  final String course;
  final String? courseCode;
  final String? courseName;
  final String? staffName;
  final String? origWeek;
  final String origDate;
  final String origTime;
  final String? origVenue;
  final String classType;
  final String group;
  final String reason;
  final String replacementDate;
  final String replacementTime;
  final String venue;
  final String? fileName;
  final String? pdfDocument;
  final String? documentUrl;
  final String? documentData;
  final String status; // 'Pending', 'Approved', 'Rejected', 'Cancelled'
  final String? reviewedBy;
  final String? remarks; // Admin remark
  final String? createdAt;
  final String? updatedAt;

  const ReplacementApplication({
    required this.id,
    this.slotId,
    this.weekNumber,
    required this.course,
    this.courseCode,
    this.courseName,
    this.staffName,
    this.origWeek,
    required this.origDate,
    required this.origTime,
    this.origVenue,
    required this.classType,
    required this.group,
    required this.reason,
    required this.replacementDate,
    required this.replacementTime,
    required this.venue,
    this.fileName,
    this.pdfDocument,
    this.documentUrl,
    this.documentData,
    this.status = 'Pending',
    this.reviewedBy = 'Unreviewed',
    this.remarks,
    this.createdAt,
    this.updatedAt,
  });

  ReplacementApplication copyWith({
    String? id,
    String? slotId,
    int? weekNumber,
    String? course,
    String? courseCode,
    String? courseName,
    String? staffName,
    String? origWeek,
    String? origDate,
    String? origTime,
    String? origVenue,
    String? classType,
    String? group,
    String? reason,
    String? replacementDate,
    String? replacementTime,
    String? venue,
    String? fileName,
    String? pdfDocument,
    String? documentUrl,
    String? documentData,
    String? status,
    String? reviewedBy,
    String? remarks,
    String? createdAt,
    String? updatedAt,
  }) {
    return ReplacementApplication(
      id: id ?? this.id,
      slotId: slotId ?? this.slotId,
      weekNumber: weekNumber ?? this.weekNumber,
      course: course ?? this.course,
      courseCode: courseCode ?? this.courseCode,
      courseName: courseName ?? this.courseName,
      staffName: staffName ?? this.staffName,
      origWeek: origWeek ?? this.origWeek,
      origDate: origDate ?? this.origDate,
      origTime: origTime ?? this.origTime,
      origVenue: origVenue ?? this.origVenue,
      classType: classType ?? this.classType,
      group: group ?? this.group,
      reason: reason ?? this.reason,
      replacementDate: replacementDate ?? this.replacementDate,
      replacementTime: replacementTime ?? this.replacementTime,
      venue: venue ?? this.venue,
      fileName: fileName ?? this.fileName,
      pdfDocument: pdfDocument ?? this.pdfDocument,
      documentUrl: documentUrl ?? this.documentUrl,
      documentData: documentData ?? this.documentData,
      status: status ?? this.status,
      reviewedBy: reviewedBy ?? this.reviewedBy,
      remarks: remarks ?? this.remarks,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory ReplacementApplication.fromJson(Map<String, dynamic> json) {
    final rawWeek = json['week_number'];
    final weekNum = rawWeek != null ? int.tryParse(rawWeek.toString()) : 1;

    final rawCourseCode = json['course_code']?.toString() ?? '';
    String rawCourseName = json['course_name']?.toString() ?? '';
    if (rawCourseCode.isNotEmpty && rawCourseName.toLowerCase().startsWith(rawCourseCode.toLowerCase())) {
      rawCourseName = rawCourseName.substring(rawCourseCode.length).trim();
      rawCourseName = rawCourseName.replaceAll(RegExp(r'^[-:\s]+'), '');
    }

    final fullCourse = rawCourseCode.isNotEmpty
        ? (rawCourseName.isNotEmpty ? '$rawCourseCode $rawCourseName' : rawCourseCode)
        : rawCourseName;

    final docFile = json['supporting_document']?.toString() ??
        json['pdf_document']?.toString() ??
        json['file_name']?.toString();
    final pdfDoc = json['pdf_document']?.toString() ??
        (docFile != null && docFile.toLowerCase().endsWith('.pdf') ? docFile : null);

    return ReplacementApplication(
      id: json['request_id']?.toString() ?? '',
      slotId: json['slot_id']?.toString(),
      weekNumber: weekNum,
      course: fullCourse,
      courseCode: rawCourseCode,
      courseName: rawCourseName,
      staffName: json['staff_name']?.toString(),
      origWeek: 'Week ${weekNum ?? 1}',
      origDate: json['original_date']?.toString() ?? '',
      origTime: json['original_time']?.toString() ?? '',
      origVenue: json['orig_venue']?.toString() ??
          json['orig_room']?.toString() ??
          json['original_venue']?.toString() ??
          json['original_room']?.toString(),
      classType: json['class_type']?.toString() ?? 'Class',
      group: json['class_group']?.toString() ?? 'RSW2G1',
      reason: json['reason']?.toString() ?? '',
      replacementDate: json['replacement_date']?.toString() ?? '',
      replacementTime: json['replacement_time']?.toString() ?? '',
      venue: json['venue']?.toString() ?? '',
      fileName: docFile,
      pdfDocument: pdfDoc,
      documentUrl: json['document_url']?.toString(),
      documentData: json['document_data']?.toString(),
      status: (json['status']?.toString() == 'Pending Approval') ? 'Pending' : (json['status']?.toString() ?? 'Pending'),
      reviewedBy: json['reviewed_by']?.toString() ?? 'Unreviewed',
      remarks: json['remarks']?.toString(),
      createdAt: json['created_at']?.toString(),
      updatedAt: json['updated_at']?.toString(),
    );
  }
}
