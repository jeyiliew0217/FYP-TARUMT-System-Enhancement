import 'package:flutter/material.dart';

class CourseAttendance {
  final String course;
  final String code;
  final Color color;
  final int attended;
  final int classesPassed;
  final int total;
  final int presentCount;
  final int absentCount;
  final int leaveCount;
  final double? attendedHours;
  final double? totalHours;
  final int? percentageOverride;

  const CourseAttendance({
    required this.course,
    required this.code,
    required this.color,
    required this.attended,
    required this.classesPassed,
    this.presentCount = 0,
    this.absentCount = 0,
    this.leaveCount = 0,
    this.attendedHours,
    this.totalHours,
    this.percentageOverride,
    int? total,
  }) : total = total ?? classesPassed;

  /// Percentage calculation: (total contact hours attended / total contact hours passed) * 100
  int get percentage {
    if (percentageOverride != null) return percentageOverride!;
    if (totalHours != null && totalHours! > 0) {
      return (((attendedHours ?? attended.toDouble()) / totalHours!) * 100).round();
    }
    return classesPassed == 0 ? (attended > 0 ? 100 : 0) : ((attended / classesPassed) * 100).round();
  }

  String get statusText {
    if (percentage >= 80) return 'Safe';
    return 'At Risk';
  }

  Color get statusTextColor {
    if (percentage >= 80) return const Color(0xFF166534);
    return const Color(0xFFDC2626);
  }

  Color get statusBgColor {
    if (percentage >= 80) return const Color(0xFFDCFCE7);
    return const Color(0xFFFEE2E2);
  }

  Color get chartColor => statusTextColor;
}

class AttendanceHistoryItem {
  final String date;
  final String day;
  final String time;
  final String type;
  final String room;
  final String status; // 'taken', 'absent', 'leave', 'replaced', 'upcoming'
  final String? remark;
  final bool isReplacement;
  final int? weekNumber;

  const AttendanceHistoryItem({
    required this.date,
    required this.day,
    required this.time,
    required this.type,
    required this.room,
    required this.status,
    this.remark,
    this.isReplacement = false,
    this.weekNumber,
  });
}

class StudentAttendanceRecord {
  final String id;
  final String name;
  final String group;
  String status; // 'Present', 'Absent', 'Leave', 'Late'
  final String registeredTime;
  final String remark;
  final bool hasRecord;

  StudentAttendanceRecord({
    required this.id,
    required this.name,
    required this.group,
    required this.status,
    required this.registeredTime,
    this.remark = '',
    this.hasRecord = false,
  });
}

class TeachingSession {
  final String id;
  final String subject;
  final String code;
  final String type;
  final String group;
  final String room;
  final String time;
  final String date;
  final int totalStudents;
  final bool isReplacement;

  const TeachingSession({
    required this.id,
    required this.subject,
    required this.code,
    required this.type,
    required this.group,
    required this.room,
    required this.time,
    required this.date,
    required this.totalStudents,
    this.isReplacement = false,
  });
}
