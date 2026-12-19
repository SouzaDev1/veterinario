import 'package:flutter_test/flutter_test.dart';
import 'package:veterinario/core/reproduction/protocol_schedule.dart';

void main() {
  group('calculateProtocolDates', () {
    test('calculates D0, D8 and D10 from the calendar date', () {
      final dates = calculateProtocolDates(DateTime(2026, 12, 19, 23, 45));

      expect(dates.d0, DateTime.utc(2026, 12, 19));
      expect(dates.d8, DateTime.utc(2026, 12, 27));
      expect(dates.d10, DateTime.utc(2026, 12, 29));
    });

    test('supports veterinarian-configured intervals', () {
      final dates = calculateProtocolDates(
        DateTime(2026, 12, 19),
        d8OffsetDays: 6,
        d10OffsetDays: 12,
      );

      expect(dates.d8, DateTime.utc(2026, 12, 25));
      expect(dates.d10, DateTime.utc(2026, 12, 31));
    });

    test('rejects invalid step ordering', () {
      expect(
        () => calculateProtocolDates(
          DateTime(2026, 12, 19),
          d8OffsetDays: 8,
          d10OffsetDays: 8,
        ),
        throwsArgumentError,
      );
    });
  });

  group('getProtocolStepProgress', () {
    final today = DateTime(2026, 12, 19);

    test('marks a step as blocked until its prerequisite is complete', () {
      final progress = getProtocolStepProgress(
        dueDate: DateTime(2026, 12, 19),
        today: today,
        prerequisiteCompleted: false,
      );

      expect(progress.status, ProtocolStepStatus.blocked);
    });

    test('distinguishes overdue, today, upcoming and completed steps', () {
      expect(
        getProtocolStepProgress(
          dueDate: DateTime(2026, 12, 18),
          today: today,
        ).status,
        ProtocolStepStatus.overdue,
      );
      expect(
        getProtocolStepProgress(
          dueDate: today,
          today: today,
        ).status,
        ProtocolStepStatus.today,
      );

      final upcoming = getProtocolStepProgress(
        dueDate: DateTime(2026, 12, 22),
        today: today,
      );
      expect(upcoming.status, ProtocolStepStatus.upcoming);
      expect(upcoming.daysRemaining, 3);

      expect(
        getProtocolStepProgress(
          dueDate: today,
          today: today,
          completedOn: today,
        ).status,
        ProtocolStepStatus.completed,
      );
    });
  });
}
