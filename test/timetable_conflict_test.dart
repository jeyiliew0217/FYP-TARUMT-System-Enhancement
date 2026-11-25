import 'package:flutter_test/flutter_test.dart';
import 'package:tarumt_portal_1/services/timetable_export_service.dart';

void main() {
  group('Timetable Conflict Detection Logic Tests', () {
    test('Overlapping intervals are correctly identified', () {
      bool isOverlapping(String timeA, String timeB) {
        final sA = TimetableExportService.getStartMinutes(timeA);
        final eA = TimetableExportService.getEndMinutes(timeA, sA);
        final sB = TimetableExportService.getStartMinutes(timeB);
        final eB = TimetableExportService.getEndMinutes(timeB, sB);
        return sA < eB && eA > sB;
      }

      // Exact same interval
      expect(isOverlapping('14:00 - 16:00', '14:00 - 16:00'), isTrue);

      // Overlapping start/end
      expect(isOverlapping('13:00 - 15:00', '14:00 - 16:00'), isTrue);
      expect(isOverlapping('14:30 - 15:30', '14:00 - 16:00'), isTrue);
      expect(isOverlapping('15:00 - 17:00', '14:00 - 16:00'), isTrue);

      // Consecutive / Back-to-back classes (Should NOT clash)
      expect(isOverlapping('12:00 - 14:00', '14:00 - 16:00'), isFalse);
      expect(isOverlapping('14:00 - 16:00', '16:00 - 18:00'), isFalse);

      // Completely separate times
      expect(isOverlapping('08:00 - 10:00', '14:00 - 16:00'), isFalse);
    });
  });
}

