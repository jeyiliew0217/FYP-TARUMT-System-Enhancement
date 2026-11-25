import 'package:flutter_test/flutter_test.dart';
import 'package:tarumt_portal_1/utils/academic_calendar.dart';

void main() {
  group('isClassPassed Unit Tests', () {
    // Semester starts Monday Nov 2, 2026.
    // Week 1: 02/11/2026 - 08/11/2026
    // Week 2: 09/11/2026 - 15/11/2026

    test('marks class as passed if date is strictly before simulated current date', () {
      // Simulate today is Sunday, 8 Nov 2026 10:00 AM
      final testNow = DateTime(2026, 11, 8, 10, 0);

      // Week 1 Monday (2 Nov 2026) -> passed
      expect(isClassPassed(1, 'Monday', '08:00 - 10:00', testNow), isTrue);

      // Week 1 Tuesday (3 Nov 2026) -> passed
      expect(isClassPassed(1, 'Tuesday', '14:00 - 16:00', testNow), isTrue);

      // Week 1 Friday (6 Nov 2026) -> passed
      expect(isClassPassed(1, 'Friday', '10:00 - 12:00', testNow), isTrue);

      // Week 1 Saturday (7 Nov 2026) -> passed
      expect(isClassPassed(1, 'Saturday', '08:00 - 10:00', testNow), isTrue);
    });

    test('marks class as NOT passed if date is in a future week', () {
      // Simulate today is Sunday, 8 Nov 2026
      final testNow = DateTime(2026, 11, 8, 10, 0);

      // Week 2 Monday (9 Nov 2026) -> NOT passed
      expect(isClassPassed(2, 'Monday', '08:00 - 10:00', testNow), isFalse);

      // Week 3 Wednesday -> NOT passed
      expect(isClassPassed(3, 'Wednesday', '14:00 - 16:00', testNow), isFalse);
    });

    test('evaluates same-day classes correctly based on class end time', () {
      // Simulate today is Sunday, 8 Nov 2026 at 11:30 AM
      final testNow = DateTime(2026, 11, 8, 11, 30);

      // Sunday 08:00 - 10:00 ended at 10:00 -> passed!
      expect(isClassPassed(1, 'Sunday', '08:00 - 10:00', testNow), isTrue);

      // Sunday 10:00 - 12:00 ends at 12:00 -> not passed yet (still ongoing)
      expect(isClassPassed(1, 'Sunday', '10:00 - 12:00', testNow), isFalse);

      // Sunday 14:00 - 16:00 starts in the afternoon -> not passed
      expect(isClassPassed(1, 'Sunday', '14:00 - 16:00', testNow), isFalse);
    });

    test('handles invalid day gracefully without error', () {
      final testNow = DateTime(2026, 11, 8, 10, 0);
      expect(isClassPassed(1, 'NonExistentDay', '08:00 - 10:00', testNow), isFalse);
    });
  });
}

