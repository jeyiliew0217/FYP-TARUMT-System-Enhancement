import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class LeaveApplication {
  final String id;
  final String studentId;
  final String studentName;
  final String startDate; // 'YYYY-MM-DD'
  final String endDate;   // 'YYYY-MM-DD'
  final String reasonCategory; // 'Medical', 'Personal', 'Family Emergency', 'Academic Event', 'Other'
  final String reason;
  final String status; // 'Pending', 'Approved', 'Rejected'
  final String? supportingDocument;
  final String? documentData; // Base64
  final String? adminRemarks;
  final String? createdAt;
  final String? updatedAt;

  const LeaveApplication({
    required this.id,
    required this.studentId,
    required this.studentName,
    required this.startDate,
    required this.endDate,
    this.reasonCategory = 'Medical',
    required this.reason,
    this.status = 'Pending',
    this.supportingDocument,
    this.documentData,
    this.adminRemarks,
    this.createdAt,
    this.updatedAt,
  });

  int get durationDays {
    try {
      final start = DateTime.parse(startDate);
      final end = DateTime.parse(endDate);
      return end.difference(start).inDays + 1;
    } catch (_) {
      return 1;
    }
  }

  bool get isSingleDay => startDate == endDate || durationDays <= 1;

  String get formattedDuration => isSingleDay ? '1 Day' : '$durationDays Days';

  String get dateRangeDisplay {
    try {
      final start = DateTime.parse(startDate);
      final end = DateTime.parse(endDate);
      final startFmt = DateFormat('d MMM yyyy').format(start);
      if (isSingleDay) {
        return '$startFmt (1 Day)';
      }
      final endFmt = DateFormat('d MMM yyyy').format(end);
      return '$startFmt - $endFmt ($durationDays Days)';
    } catch (_) {
      return isSingleDay ? '$startDate (1 Day)' : '$startDate - $endDate ($durationDays Days)';
    }
  }

  Color get statusColor {
    final s = status.trim().toLowerCase();
    if (s == 'approved') return const Color(0xFF166534);
    if (s == 'rejected') return const Color(0xFF991B1B);
    return const Color(0xFF92400E); // Pending: amber
  }

  Color get statusBgColor {
    final s = status.trim().toLowerCase();
    if (s == 'approved') return const Color(0xFFDCFCE7);
    if (s == 'rejected') return const Color(0xFFFEE2E2);
    return const Color(0xFFFEF3C7); // Pending: amber
  }

  Color get statusBorderColor {
    final s = status.trim().toLowerCase();
    if (s == 'approved') return const Color(0xFF86EFAC);
    if (s == 'rejected') return const Color(0xFFFCA5A5);
    return const Color(0xFFFDE68A);
  }

  IconData get categoryIcon {
    final cat = reasonCategory.toLowerCase();
    if (cat.contains('med') || cat.contains('sick')) return Icons.local_hospital_rounded;
    if (cat.contains('person')) return Icons.person_rounded;
    if (cat.contains('fam')) return Icons.family_restroom_rounded;
    if (cat.contains('acad') || cat.contains('event')) return Icons.school_rounded;
    return Icons.assignment_late_rounded;
  }

  factory LeaveApplication.fromJson(Map<String, dynamic> json) {
    return LeaveApplication(
      id: json['application_id']?.toString() ?? json['applicationId']?.toString() ?? json['id']?.toString() ?? '',
      studentId: json['student_id']?.toString() ?? json['studentId']?.toString() ?? json['user_id']?.toString() ?? json['userId']?.toString() ?? '',
      studentName: json['student_name']?.toString() ?? json['studentName']?.toString() ?? json['name']?.toString() ?? '',
      startDate: json['start_date']?.toString() ?? json['startDate']?.toString() ?? '',
      endDate: json['end_date']?.toString() ?? json['endDate']?.toString() ?? '',
      reasonCategory: json['reason_category']?.toString() ?? json['reasonCategory']?.toString() ?? json['category']?.toString() ?? 'Medical',
      reason: json['reason']?.toString() ?? '',
      status: json['status']?.toString() ?? 'Pending',
      supportingDocument: json['supporting_document']?.toString() ?? json['supportingDocument']?.toString() ?? json['fileName']?.toString(),
      documentData: json['document_data']?.toString() ?? json['documentData']?.toString(),
      adminRemarks: json['admin_remarks']?.toString() ?? json['adminRemarks']?.toString() ?? json['remarks']?.toString(),
      createdAt: json['created_at']?.toString() ?? json['createdAt']?.toString(),
      updatedAt: json['updated_at']?.toString() ?? json['updatedAt']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'application_id': id,
      'student_id': studentId,
      'student_name': studentName,
      'start_date': startDate,
      'end_date': endDate,
      'reason_category': reasonCategory,
      'reason': reason,
      'status': status,
      'supporting_document': supportingDocument,
      'document_data': documentData,
      'admin_remarks': adminRemarks,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }
}

