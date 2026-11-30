import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_on/providers/match_provider.dart';

void main() {
  // Fixed reference so the assertions don't depend on when the suite runs.
  final now = DateTime(2026, 7, 24, 18, 0);

  bool inFilter(DateTime when, DateFilter filter, {DateTimeRange? range}) =>
      matchesDateFilter(when, filter, now: now, customRange: range);

  group('DateFilter.last15', () {
    test('keeps matches inside the 15-day window', () {
      expect(inFilter(now.subtract(const Duration(hours: 3)), DateFilter.last15),
          isTrue);
      expect(inFilter(now.subtract(const Duration(days: 14, hours: 23)),
              DateFilter.last15),
          isTrue);
    });

    test('drops matches older than the window', () {
      expect(inFilter(now.subtract(const Duration(days: 15, minutes: 1)),
              DateFilter.last15),
          isFalse);
      expect(
          inFilter(now.subtract(const Duration(days: 90)), DateFilter.last15),
          isFalse);
    });

    test('drops upcoming matches', () {
      expect(inFilter(now.add(const Duration(minutes: 1)), DateFilter.last15),
          isFalse);
      expect(inFilter(now.add(const Duration(days: 3)), DateFilter.last15),
          isFalse);
    });
  });

  group('forward filters still exclude the past', () {
    final yesterday = now.subtract(const Duration(days: 1));

    test('upcoming, next7 and next30 drop yesterday', () {
      expect(inFilter(yesterday, DateFilter.upcoming), isFalse);
      expect(inFilter(yesterday, DateFilter.next7), isFalse);
      expect(inFilter(yesterday, DateFilter.next30), isFalse);
    });

    test('a match that just kicked off still counts as upcoming', () {
      expect(inFilter(now.subtract(const Duration(minutes: 10)),
              DateFilter.upcoming),
          isTrue);
    });

    test('next7 keeps day 6 and drops day 8', () {
      expect(inFilter(now.add(const Duration(days: 6)), DateFilter.next7),
          isTrue);
      expect(inFilter(now.add(const Duration(days: 8)), DateFilter.next7),
          isFalse);
    });
  });

  group('other filters', () {
    test('today is same-day only, including matches already past', () {
      expect(inFilter(DateTime(2026, 7, 24, 21, 0), DateFilter.today), isTrue);
      // Already happened today — still included (shown dimmed/"Past" in UI).
      expect(inFilter(DateTime(2026, 7, 24, 9, 0), DateFilter.today), isTrue);
      expect(inFilter(DateTime(2026, 7, 25, 9, 0), DateFilter.today), isFalse);
      expect(inFilter(DateTime(2026, 7, 23, 21, 0), DateFilter.today), isFalse);
    });

    test('custom range is inclusive of both end days', () {
      final range = DateTimeRange(
        start: DateTime(2026, 7, 20),
        end: DateTime(2026, 7, 22),
      );
      expect(inFilter(DateTime(2026, 7, 20, 8, 0), DateFilter.custom,
              range: range),
          isTrue);
      expect(inFilter(DateTime(2026, 7, 22, 20, 0), DateFilter.custom,
              range: range),
          isTrue);
      expect(inFilter(DateTime(2026, 7, 19, 20, 0), DateFilter.custom,
              range: range),
          isFalse);
      expect(inFilter(DateTime(2026, 7, 23, 8, 0), DateFilter.custom,
              range: range),
          isFalse);
    });

    test('custom with no range picked yet behaves like upcoming', () {
      expect(inFilter(now.add(const Duration(days: 2)), DateFilter.custom),
          isTrue);
      expect(inFilter(now.subtract(const Duration(days: 2)), DateFilter.custom),
          isFalse);
    });
  });
}
