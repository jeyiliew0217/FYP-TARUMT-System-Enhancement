import 'package:flutter/material.dart';

enum ClassType { lecture, practical, tutorial }

class TimetableSlot {
  final String? slotId;
  final String time;
  final String subject;
  final String room;
  final String lecturer;
  final String type; // 'Lecture', 'Practical', 'Tutorial'
  final Color color;
  final String? classGroup;
  final String? day;
  final int? enrolledStudentsCount;
  final bool isReplacement;

  const TimetableSlot({
    this.slotId,
    required this.time,
    required this.subject,
    required this.room,
    required this.lecturer,
    required this.type,
    required this.color,
    this.classGroup,
    this.day,
    this.enrolledStudentsCount,
    this.isReplacement = false,
  });

  factory TimetableSlot.fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String? ?? 'Lecture';
    final courseCode = json['course_code'] as String? ?? '';
    final subjectName = json['subject'] as String? ?? '';
    final fullSubject = (courseCode.isNotEmpty && !subjectName.contains(courseCode))
        ? '$courseCode $subjectName'
        : (subjectName.isNotEmpty ? subjectName : courseCode);

    return TimetableSlot(
      slotId: json['slot_id'] as String?,
      time: json['time_slot'] as String? ?? '',
      subject: fullSubject,
      room: json['room'] as String? ?? '',
      lecturer: json['lecturer'] as String? ?? '',
      type: type,
      color: getColorForType(type),
      classGroup: json['class_group'] as String?,
      day: json['day_of_week'] as String? ?? json['day'] as String?,
      enrolledStudentsCount: int.tryParse(json['enrolled_students_count']?.toString() ?? ''),
      isReplacement: json['is_replacement'] == true || json['isReplacement'] == true,
    );
  }

  static Color getColorForType(String type) {
    if (type == 'Lecture') return const Color(0xFF7C3AED);
    if (type == 'Practical' || type == 'Lab') return const Color(0xFF166534);
    return const Color(0xFF1D4ED8); // Tutorial
  }
}
