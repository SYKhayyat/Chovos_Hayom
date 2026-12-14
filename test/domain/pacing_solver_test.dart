import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/usecases/day_amount.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/pacing_solver.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// A predicate that treats [rest] as a day the plan asks nothing on, and every
/// other day as costing the same as [amount].
int Function(Day) asksEvery(int amount, {Set<Day> rest = const {}}) =>
    (day) => rest.contains(day) ? 0 : amount;

void main() {
  // 1970-01-04 is a Sunday, so the fixtures below are readable.
  const sunday = Day(3);
  const monday = Day(4);
  const tuesday = Day(5);

  group('forFinish — how much a day to land on a date', () {
    test('divides by the days the plan is actually open', () {
      // 100 units, 10 open days, no rest days.
      final fit = PacingSolver.forFinish(
        remaining: 100,
        from: monday,
        finish: monday + 9,
        asksOn: asksEvery(7),
      )!;
      expect(fit.perDay, 10);
      expect(fit.openDays, 10);
      expect(fit.finish, monday + 9);
    });

    test('a rest day is not a working day, and the rate goes up because of it', () {
      // The naive answer is 10 a day (100 over 10 calendar days). Two rest days
      // leave eight, so it is 13 — and that difference is the whole reason this
      // takes a predicate instead of two dates.
      final rest = {monday + 2, monday + 5};
      final fit = PacingSolver.forFinish(
        remaining: 100,
        from: monday,
        finish: monday + 9,
        asksOn: asksEvery(7, rest: rest),
      )!;
      expect(fit.openDays, 8);
      expect(fit.perDay, 13, reason: '100 over 8 open days rounds up');
    });

    test('rounds up, because finishing late is not keeping up', () {
      expect(
        PacingSolver.forFinish(
          remaining: 25,
          from: monday,
          finish: monday + 3,
          asksOn: asksEvery(7),
        )!.perDay,
        7,
        reason: '25 over 4 days is 6.25, and 6 would land on day five',
      );
    });

    test('nothing left to do has no rate', () {
      expect(
        PacingSolver.forFinish(
          remaining: 0,
          from: monday,
          finish: monday + 3,
          asksOn: asksEvery(7),
        ),
        isNull,
        reason: '"0 a day" is not an answer to "how do I finish by Purim"',
      );
    });

    test(
      'a window with no open day is refused rather than divided by zero',
      () {
        expect(
          PacingSolver.forFinish(
            remaining: 50,
            from: monday,
            finish: monday + 5,
            asksOn: (day) => 0,
          ),
          isNull,
        );
      },
    );

    test('a finish in the past is not a plan', () {
      expect(
        PacingSolver.forFinish(
          remaining: 10,
          from: tuesday,
          finish: monday,
          asksOn: asksEvery(3),
        ),
        isNull,
      );
    });

    test('a single-day window asks for everything at once', () {
      final fit = PacingSolver.forFinish(
        remaining: 40,
        from: monday,
        finish: monday,
        asksOn: asksEvery(1),
      )!;
      expect(fit.perDay, 40);
      expect(fit.openDays, 1);
    });
  });

  group('finishFor — when a rate lands', () {
    test('a flat rate counts open days, not calendar days', () {
      final fit = PacingSolver.finishFor(
        remaining: 30,
        from: monday,
        perDay: 10,
        asksOn: asksEvery(10),
      )!;
      expect(
        fit.finish,
        monday + 2,
        reason: 'ten a day, thirty units, three days',
      );
      expect(fit.openDays, 3);
    });

    test('rest days push the date out instead of eating the work', () {
      final rest = {monday + 1, monday + 2};
      final fit = PacingSolver.finishFor(
        remaining: 30,
        from: monday,
        perDay: 10,
        asksOn: asksEvery(10, rest: rest),
      )!;
      // Monday works, Tuesday and Wednesday rest, so the third working day is
      // Friday — Day(8), 1970-01-09.
      expect(fit.finish, monday + 4);
      expect(fit.openDays, 3, reason: 'still three working days');
    });

    test('the last day shrinks to what is actually owed', () {
      final fit = PacingSolver.finishFor(
        remaining: 25,
        from: monday,
        perDay: 10,
        asksOn: asksEvery(10),
      )!;
      expect(fit.finish, monday + 2, reason: '10 + 10 + 5');
      expect(fit.perDay, 10);
    });

    test('finishing today when today is enough', () {
      final fit = PacingSolver.finishFor(
        remaining: 4,
        from: sunday,
        perDay: 10,
        asksOn: asksEvery(10),
      )!;
      expect(fit.finish, sunday);
    });

    test('a plan that asks nothing never finishes, and says so', () {
      expect(
        PacingSolver.finishFor(
          remaining: 10,
          from: monday,
          perDay: 5,
          asksOn: (day) => 0,
        ),
        isNull,
      );
    });

    test('a zero rate is refused rather than looped on', () {
      expect(
        PacingSolver.finishFor(
          remaining: 10,
          from: monday,
          perDay: 0,
          asksOn: asksEvery(5),
        ),
        isNull,
      );
    });

    test('the horizon bounds a pathological plan', () {
      // Opens one day in a thousand: reachable, but not inside the horizon.
      final fit = PacingSolver.finishFor(
        remaining: 5,
        from: monday,
        perDay: 1,
        asksOn: (day) => (day.ordinal - monday.ordinal) % 1000 == 0 ? 1 : 0,
      );
      expect(fit, isNull);
    });
  });

  group('the two directions agree', () {
    test('the rate for a finish, run forward, lands on that finish', () {
      // The property that makes the editor's two fields one statement: ask for a
      // rate that fits a window, then project that rate — it must arrive on the
      // day you named, or the screen contradicts itself.
      for (final restCount in [0, 1, 3]) {
        final rest = {for (var i = 0; i < restCount; i++) monday + 2 * i + 1};
        final asks = asksEvery(1, rest: rest);
        final finish = monday + 13;
        final fit = PacingSolver.forFinish(
          remaining: 97,
          from: monday,
          finish: finish,
          asksOn: asks,
        )!;
        final back = PacingSolver.finishFor(
          remaining: 97,
          from: monday,
          perDay: fit.perDay,
          asksOn: asks,
        )!;
        expect(
          back.finish,
          finish,
          reason:
              'rate ${fit.perDay} over ${fit.openDays} open days must land on '
              'the window it was derived from',
        );
      }
    });
  });

  group('from a plan, through its own rows', () {
    DayInfo info(Day day) =>
        DayInfo(day: day, weekday: day.weekday, dayOfMonth: day.midnight.day);

    test('a weekday rest day lengthens the run', () {
      // The plan rests on Shabbos (`DateTime.saturday`), so 20 units at 10 a day
      // take three calendar days when the middle one is Shabbos.
      final plan = LearningPlan(
        id: 'p',
        name: 'P',
        unitsPerDay: 10,
        when: WhenTable([
          WhenRow(
            kind: WhenKind.weekday,
            amount: 0,
            weekday: DateTime.saturday,
          ),
        ]),
      );
      // Friday 1970-01-09 is Day(8); Saturday is Day(9).
      const friday = Day(8);
      expect(DayAmount.of(plan, info(const Day(9))), 0);
      final fit = PacingSolver.finishFor(
        remaining: 20,
        from: friday,
        perDay: 10,
        asksOn: (day) => DayAmount.of(plan, info(day)),
      )!;
      expect(fit.finish, const Day(10), reason: 'Friday, then Sunday');
    });
  });
}
