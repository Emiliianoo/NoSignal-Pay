import 'package:flutter_test/flutter_test.dart';
import 'package:nosignal_pay/core/dates.dart';

void main() {
  // Local times, so the result does not depend on the machine's time zone.
  test('formats afternoon times with p. m.', () {
    expect(
      formatDateTime(DateTime(2026, 11, 12, 20, 27)),
      '12 nov 2026, 8:27 p. m.',
    );
  });

  test('midnight and noon are 12', () {
    expect(
      formatDateTime(DateTime(2026, 1, 3, 0, 5)),
      '3 ene 2026, 12:05 a. m.',
    );
    expect(
      formatDateTime(DateTime(2026, 5, 9, 12, 0)),
      '9 may 2026, 12:00 p. m.',
    );
  });

  test('formatTime shows only the time', () {
    expect(formatTime(DateTime(2026, 11, 12, 9, 3)), '9:03 a. m.');
  });

  group('formatRecentDateTime', () {
    final now = DateTime(2026, 11, 13, 10, 0);

    test('today and yesterday by name', () {
      expect(
        formatRecentDateTime(DateTime(2026, 11, 13, 6, 42), now: now),
        'Hoy, 6:42 a. m.',
      );
      expect(
        formatRecentDateTime(DateTime(2026, 11, 12, 21, 3), now: now),
        'Ayer, 9:03 p. m.',
      );
    });

    test('older days with the full date', () {
      expect(
        formatRecentDateTime(DateTime(2026, 11, 10, 20, 20), now: now),
        '10 nov 2026, 8:20 p. m.',
      );
    });

    test('compares calendar days, not 24-hour blocks', () {
      // One minute ago, but on the previous day.
      expect(
        formatRecentDateTime(
          DateTime(2026, 11, 12, 23, 59),
          now: DateTime(2026, 11, 13, 0, 0),
        ),
        'Ayer, 11:59 p. m.',
      );
    });
  });

  group('formatDayLabel', () {
    final now = DateTime(2026, 11, 13, 10, 0);

    test('Hoy, Ayer and the day of the month', () {
      expect(formatDayLabel(DateTime(2026, 11, 13, 1), now: now), 'Hoy');
      expect(formatDayLabel(DateTime(2026, 11, 12, 23), now: now), 'Ayer');
      expect(
        formatDayLabel(DateTime(2026, 11, 10), now: now),
        '10 de noviembre',
      );
    });

    test('adds the year when it is another year', () {
      expect(
        formatDayLabel(DateTime(2025, 12, 31), now: DateTime(2026, 1, 2)),
        '31 de diciembre de 2025',
      );
    });

    test('Ayer works across a month and a year boundary', () {
      expect(
        formatDayLabel(DateTime(2025, 12, 31, 22), now: DateTime(2026, 1, 1)),
        'Ayer',
      );
    });
  });

  test('a UTC time is shown in local time', () {
    final utc = DateTime.utc(2026, 11, 13, 2, 0);
    expect(formatTime(utc), formatTime(utc.toLocal()));
    expect(localDay(utc), localDay(utc.toLocal()));
  });
}
