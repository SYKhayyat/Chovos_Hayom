import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/usecases/calculator_draft.dart';
import 'package:flutter_test/flutter_test.dart';

/// `R8`'s scratchpad: the calculator's two boxes as a plan in miniature.
///
/// The behaviours asserted here used to be `Predictor`'s, in a method
/// (`finishDateWithShabbos`) that walked a week of its own amounts alongside a
/// flat-pace walk and a cycle walk — three arithmetics for one question, and the
/// three disagreed at the edges. The covers moved here with the work: a different
/// amount on Saturday is a row, and a row is read by `DayAmount` and walked by the
/// projection the whole app uses.
void main() {
  /// 1 January 2026 is a Thursday, so the walk meets its first Shabbos on its
  /// third day — which is what makes the alignment tests below mean something.
  final thursday = Day.of(DateTime(2026, 1, 1));

  group('a flat pace', () {
    test('counts today as the first learning day', () {
      // 10 units at 2 a day is five days, so the fifth day is the finish.
      expect(
        CalculatorDraft(perDay: 2).finishFor(remaining: 10, from: thursday),
        thursday + 4,
      );
    });

    test('a pace that asks nothing never finishes', () {
      expect(
        CalculatorDraft(perDay: 0).finishFor(remaining: 10, from: thursday),
        isNull,
      );
    });

    test('nothing left finishes today, not tomorrow', () {
      expect(
        CalculatorDraft(perDay: 2).finishFor(remaining: 0, from: thursday),
        thursday,
      );
    });

    test('a pace too slow to land inside the horizon is null, not a date', () {
      // 12,092 units at a hundredth of a unit a day is three thousand years.
      expect(
        CalculatorDraft(
          perDay: 1,
        ).finishFor(remaining: 1209200, from: thursday),
        isNull,
        reason:
            'the horizon is ten years; past it, "never" is the honest answer',
      );
    });
  });

  group('a different amount on Shabbos', () {
    test('an equal amount reduces to the flat pace', () {
      expect(
        CalculatorDraft(
          perDay: 2,
          shabbos: 2,
        ).finishFor(remaining: 10, from: thursday),
        CalculatorDraft(perDay: 2).finishFor(remaining: 10, from: thursday),
      );
    });

    test('Shabbos alone cannot cover the week, so the date is a Saturday', () {
      // Nothing on weekdays and 3 on Shabbos: the only days that move the count
      // are Saturdays, so the finish must land on one.
      final date = CalculatorDraft(
        perDay: 0,
        shabbos: 3,
      ).finishFor(remaining: 3, from: thursday);
      expect(date, Day.of(DateTime(2026, 1, 3)));
      expect(date!.weekday, DateTime.saturday);
    });

    test('a rest day pushes the finish out instead of being counted as work', () {
      // 14 units at 2 a day is seven days of work. With nothing on Shabbos one of
      // those seven days is spent resting, so the same pace lands a day later —
      // which is the whole reason a rest day is a row and not a divisor.
      final flat = CalculatorDraft(
        perDay: 2,
      ).finishFor(remaining: 14, from: thursday);
      final resting = CalculatorDraft(
        perDay: 2,
        shabbos: 0,
      ).finishFor(remaining: 14, from: thursday);
      expect(flat, thursday + 6);
      expect(resting, thursday + 7);
      expect(resting!.weekday, isNot(DateTime.saturday));
    });

    test('a heavier Shabbos finishes sooner than a flat week', () {
      // Same 14 units, but Saturday carries four: the total is reached earlier.
      final flat = CalculatorDraft(
        perDay: 2,
      ).finishFor(remaining: 14, from: thursday);
      final heavy = CalculatorDraft(
        perDay: 2,
        shabbos: 4,
      ).finishFor(remaining: 14, from: thursday);
      expect(heavy!.ordinal, lessThan(flat!.ordinal));
    });
  });

  group('what a day asks', () {
    test('no Shabbos row means every day is an ordinary day', () {
      final draft = CalculatorDraft(perDay: 5);
      expect(draft.asksOn(Day.of(DateTime(2026, 1, 3))), 5);
      expect(draft.asksOn(thursday), 5);
    });

    test('a Shabbos row is the only day it speaks about', () {
      final draft = CalculatorDraft(perDay: 5, shabbos: 0);
      final saturday = Day.of(DateTime(2026, 1, 3));
      expect(draft.asksOn(saturday), 0);
      expect(draft.asksOn(saturday - 1), 5);
      expect(
        draft.asksOn(saturday + 1),
        5,
        reason: 'the row is about Saturday, not about the weekend',
      );
    });

    test('null and zero are different statements', () {
      final saturday = Day.of(DateTime(2026, 1, 3));
      expect(
        CalculatorDraft(perDay: 5).asksOn(saturday),
        CalculatorDraft(perDay: 5, shabbos: 5).asksOn(saturday),
        reason: 'not being told about Shabbos is not the same as resting on it',
      );
      expect(
        CalculatorDraft(perDay: 5, shabbos: 0).asksOn(saturday),
        0,
        reason: 'zero is a real answer: nothing on this day',
      );
    });
  });

  group('the miniature plan', () {
    test('carries the boxes as a base amount and a row', () {
      final plan = CalculatorDraft(perDay: 7, shabbos: 0).plan;
      expect(plan.unitsPerDay, 7);
      expect(plan.when.rows, hasLength(1));
      expect(
        plan.when.byWeekday,
        {DateTime.saturday: 0},
        reason: 'the row a plan would carry for the same intention',
      );
      expect(
        plan.items,
        isEmpty,
        reason:
            'a scratchpad is not a sefer chain; the amount is the whole of it',
      );
    });

    test('no Shabbos amount is an empty table, not a row of the base', () {
      expect(CalculatorDraft(perDay: 7).plan.when.rows, isEmpty);
    });
  });
}
