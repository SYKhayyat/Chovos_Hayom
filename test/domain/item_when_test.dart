import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/usecases/day_amount.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'plan_ask_reference.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final day = Day.of(DateTime(2026, 5, 1)); // a Friday
  const none = <String>{};

  WhenRow date(int n, DateTime d, {bool add = false}) =>
      WhenRow(kind: WhenKind.date, amount: n, date: d, add: add);
  WhenRow range(int n, DateTime a, DateTime b, {bool add = false}) =>
      WhenRow(kind: WhenKind.range, amount: n, from: a, to: b, add: add);
  WhenRow weekday(int n, int wd) =>
      WhenRow(kind: WhenKind.weekday, amount: n, weekday: wd);
  WhenRow dayType(String id, int n) =>
      WhenRow(kind: WhenKind.dayType, amount: n, dayType: id);
  WhenRow any(int n) => WhenRow(kind: WhenKind.any, amount: n);

  group('the precedence table (R3)', () {
    test('nothing matching keeps the plan rate', () {
      expect(WhenTable.empty.amountFor(day, none, fallback: 3), 3);
    });

    test('date beats range beats weekday beats dayType beats any', () {
      final all = [
        any(9),
        dayType('yomtov', 8),
        weekday(7, DateTime.friday),
        range(6, DateTime(2026, 4, 28), DateTime(2026, 5, 4)),
        date(5, day.midnight),
      ];
      final table = WhenTable(all);
      expect(table.amountFor(day, {'yomtov'}, fallback: 3), 5);
      // Drop the date: the range is next, even though the weekday is more
      // specific in the everyday sense — a run of named days is a narrower claim
      // than "every Friday".
      expect(WhenTable(all.sublist(0, 4)).amountFor(day, none, fallback: 3), 6);
      expect(
        WhenTable(all.sublist(0, 3)).amountFor(day, {'yomtov'}, fallback: 3),
        7,
      );
      expect(
        WhenTable(all.sublist(0, 2)).amountFor(day, {'yomtov'}, fallback: 3),
        8,
      );
      expect(WhenTable(all.sublist(0, 1)).amountFor(day, none, fallback: 3), 9);
    });

    test('among equally specific rows the later one wins, both directions', () {
      // A second row about the same weekday overlays the first, so a correction
      // is an addition rather than an edit (R17).
      final first = WhenTable([weekday(5, DateTime.friday)]);
      final second = WhenTable([
        weekday(5, DateTime.friday),
        weekday(2, DateTime.friday),
      ]);
      expect(first.amountFor(day, none, fallback: 3), 5);
      expect(second.amountFor(day, none, fallback: 3), 2);
      // And the other way, so the rule is order and not "smaller wins".
      expect(
        WhenTable([
          weekday(2, DateTime.friday),
          weekday(5, DateTime.friday),
        ]).amountFor(day, none, fallback: 3),
        5,
      );
    });

    test('a day type only speaks when the day is marked as it', () {
      final table = WhenTable([dayType('fast', 1)]);
      expect(table.amountFor(day, none, fallback: 3), 3);
      expect(table.amountFor(day, {'fast'}, fallback: 3), 1);
    });

    test('a range is inclusive at both ends', () {
      final table = WhenTable([range(2, day.midnight, day.midnight)]);
      expect(table.amountFor(day, none, fallback: 3), 2);
      expect(table.amountFor((day + -1), none, fallback: 3), 3);
      expect(table.amountFor((day + 1), none, fallback: 3), 3);
    });

    test('a weekday row speaks on every week, not one', () {
      final table = WhenTable([weekday(1, DateTime.friday)]);
      expect(table.amountFor(day, none, fallback: 3), 1);
      expect(table.amountFor((day + 7), none, fallback: 3), 1);
      expect(table.amountFor((day + 1), none, fallback: 3), 3);
    });
  });

  group('a one-day adjustment (R17)', () {
    test('adds to the plan rate instead of replacing it', () {
      final table = WhenTable([
        any(3),
        range(1, day.midnight, day.midnight, add: true),
      ]);
      expect(
        table.amountFor(day, none, fallback: 0),
        4,
        reason: 'the plan says three, this week says one more',
      );
      expect(table.amountFor((day + 1), none, fallback: 0), 3);
    });

    test('a less specific add still applies under a more specific set', () {
      // "This week, one more than whatever else applies" is not overruled by a
      // Friday row, because it is a statement about the week, not about Friday.
      final table = WhenTable([
        weekday(1, DateTime.friday),
        range(1, DateTime(2026, 4, 28), DateTime(2026, 5, 4), add: true),
      ]);
      expect(table.amountFor(day, none, fallback: 3), 2);
    });

    test('an adjustment cannot push an amount below zero', () {
      final table = WhenTable([
        any(1),
        range(-5, day.midnight, day.midnight, add: true),
      ]);
      expect(table.amountFor(day, none, fallback: 0), 0);
    });
  });

  group('the editor view of the table', () {
    test('a run of days survives being shown in an editor and saved again', () {
      // The advanced editor holds the plan's amounts in three small maps, so a kind
      // of row it cannot show would be a kind of row it deletes on save. A `range`
      // row is now one it shows — and the round trip is the assertion, because
      // "edited the week away and lost it" is the failure this catches.
      final before = WhenTable([
        WhenRow(
          kind: WhenKind.range,
          amount: 1,
          from: DateTime(2026, 5, 4),
          to: DateTime(2026, 5, 10),
        ),
        const WhenRow(kind: WhenKind.any, amount: 3),
      ]);
      final shown = before.byRange;
      expect(shown, hasLength(1));

      final after = WhenTable.ofParts(
        weekdays: before.byWeekday,
        dates: before.byDate,
        kinds: before.byDayType,
        ranges: shown,
        keep: before,
      );
      expect(
        after.amountFor(Day.of(DateTime(2026, 5, 7)), {}, fallback: 3),
        1,
      );
      expect(after.amountFor(Day.of(DateTime(2026, 5, 11)), {}, fallback: 3), 3);
    });

    test('an add row is not in the view, and the save carries it across', () {
      final table = WhenTable([
        const WhenRow(kind: WhenKind.any, amount: 2),
        WhenRow(
          kind: WhenKind.range,
          amount: 1,
          from: DateTime(2026, 5, 4),
          to: DateTime(2026, 5, 4),
          add: true,
        ),
      ]);
      expect(table.byRange, isEmpty);
      expect(WhenTable.ofParts(keep: table).rows, hasLength(2));

      // An `any` row is kept for the same reason: the app states the plan's base
      // rate in `unitsPerDay`, so a file that states it here instead — the model's
      // own shape, `R3` — would otherwise lose it on the next save.
      const onlyBase = WhenTable([WhenRow(kind: WhenKind.any, amount: 2)]);
      expect(WhenTable.ofParts(keep: onlyBase).rows, hasLength(1));
      expect(
        WhenTable.ofParts(keep: onlyBase)
            .amountFor(Day.of(DateTime(2026, 5, 4)), {}, fallback: 1),
        2,
      );
    });

    test('and it reads the runs in the order they were added', () {
      // Overlapping runs are the case the editor has to keep straight: the later
      // row wins on a day both cover, so the order in the view is the meaning.
      final table = WhenTable([
        WhenRow(
          kind: WhenKind.range,
          amount: 4,
          from: DateTime(2026, 5, 4),
          to: DateTime(2026, 5, 10),
        ),
        WhenRow(
          kind: WhenKind.range,
          amount: 0,
          from: DateTime(2026, 5, 7),
          to: DateTime(2026, 5, 8),
        ),
      ]);
      expect(table.byRange.map((r) => r.amount), [4, 0]);
      expect(
        WhenTable.ofParts(ranges: table.byRange)
            .amountFor(Day.of(DateTime(2026, 5, 7)), {}, fallback: 9),
        0,
      );
    });
  });

  group('the table is data', () {
    test('survives a JSON round trip, day and all', () {
      final table = WhenTable([
        any(3),
        date(0, DateTime(2026, 5, 1)),
        range(2, DateTime(2026, 4, 28), DateTime(2026, 5, 4), add: true),
        weekday(1, DateTime.saturday),
        dayType('yomtov', 0),
      ]);
      final back = WhenTable.fromJson(table.toJson());
      expect(back, table);
      // The date row says zero, and the week's `add` row still speaks: nothing on
      // this day, plus the two that the week adds. Both statements hold.
      expect(back.amountFor(day, none, fallback: 0), 2);
    });

    test('an unknown kind reads as any rather than throwing', () {
      final row = WhenRow.fromJson({'kind': 'phase-of-moon', 'amount': 4});
      expect(row.kind, WhenKind.any);
      expect(row.amount, 4);
    });

    test('a malformed date is absent, not a crash', () {
      // **A row without its condition is not a rule that never fires; it is not a rule.** The
      // table drops it (its amount has no day to sit on) rather than keeping a row that would
      // either match everything or throw when asked what day it means.
      final row = WhenRow.fromJson({
        'kind': 'date',
        'amount': 2,
        'date': 'not-a-date',
      });
      expect(row.date, isNull);
      expect(row.toModel(), isNull);
      expect(WhenTable([row]).amountFor(day, none, fallback: 5), 5);
    });
  });

  group('an item holds its own rows', () {
    final info = DayInfo(day: day, weekday: day.weekday, dayOfMonth: 1);
    const plan = LearningPlan(
      id: 'p',
      name: 'p',
      unitsPerDay: 3,
      items: [PlanItem(id: 'i', nodeId: 'shas.moed.shabbos', endUnit: 10)],
    );

    test('no rows means the plan rate still answers', () {
      expect(PlanAskReference.forItem(plan.items.first, plan, info), 3);
    });

    test('rows answer before the plan does, and the plan is the fallback', () {
      final item = PlanItem(
        id: 'i',
        nodeId: 'shas.moed.shabbos',
        endUnit: 10,
        when: WhenTable([
          weekday(1, DateTime.friday),
          range(1, DateTime(2026, 4, 28), DateTime(2026, 5, 4), add: true),
        ]),
      );
      // Friday inside the adjustment week: 1, plus the week's one more.
      expect(PlanAskReference.forItem(item, plan, info), 2);
      // A Saturday inside the week's adjustment: the plan's three, plus one.
      expect(
        PlanAskReference.forItem(
          item,
          plan,
          DayInfo(day: day + 1, weekday: (day + 1).weekday, dayOfMonth: 2),
        ),
        4,
      );
      // A day outside every row gets the plan's three and nothing else.
      expect(
        PlanAskReference.forItem(
          item,
          plan,
          DayInfo(day: day + 10, weekday: (day + 10).weekday, dayOfMonth: 11),
        ),
        3,
      );
    });

    test('an item that says nothing does not overwrite the plan amount', () {
      // fallback is unitsPerDay, never the chain's own answer: an item that has
      // not spoken must not turn a Friday amount of one into the base rate.
      const item = PlanItem(id: 'i', nodeId: 'n', endUnit: 9);
      expect(PlanAskReference.forItem(item, plan, info), 3);
    });

    test('the rows survive the plan file', () {
      final withRows = LearningPlan(
        id: 'p',
        name: 'p',
        unitsPerDay: 3,
        items: [
          PlanItem(
            id: 'i',
            nodeId: 'shas.moed.shabbos',
            endUnit: 10,
            when: WhenTable([any(2), date(0, DateTime(2026, 5, 1))]),
          ),
        ],
      );
      final back = LearningPlan.fromJson(withRows.toJson());
      expect(back.items.first.when, withRows.items.first.when);
      expect(PlanAskReference.forItem(back.items.first, back, info), 0);
    });
  });

  group('a file written before amounts were rows', () {
    Map<String, dynamic> legacy({
      Map<int, int>? weekdays,
      Map<String, int>? dates,
      Map<String, int>? dayTypes,
      List<Map<String, dynamic>>? items,
    }) => {
      'id': 'p1',
      'name': 'Plan',
      'unitsPerDay': 2,
      'assignments': const [],
      'pacing': {'mode': 'amountPerDay', 'unitsPerDay': 2},
      'weekdayAmounts': ?weekdays?.map((k, v) => MapEntry('$k', v)),
      'dateAmounts': ?dates,
      'dayTypeAmounts': ?dayTypes,
      'items': items ??
          [
            {'id': 'i1', 'nodeId': 'n1'},
            {'id': 'i2', 'nodeId': 'n2'},
          ],
    };

    test('a weekday amount becomes a row on the plan', () {
      final plan = LearningPlan.fromJson(legacy(weekdays: {DateTime.tuesday: 3}));
      expect(plan.when.byWeekday, {DateTime.tuesday: 3});
      expect(
        plan.items.every((i) => i.when.rows.isEmpty),
        isTrue,
        reason: 'the plan said it, so the plan holds it — an item only holds '
            'what is different about that item',
      );
      final tuesday = Day.of(DateTime(2026, 3, 3)); // a Tuesday
      expect(DayAmount.of(plan, _info(tuesday)), 3);
      // And an item that has said nothing inherits it.
      expect(PlanAskReference.forItem(plan.items.first, plan, _info(tuesday)), 3);
      // A day it does not speak about still falls back to the plan's rate.
      final wednesday = Day.of(DateTime(2026, 3, 4));
      expect(PlanAskReference.forItem(plan.items.first, plan, _info(wednesday)), 2);
    });

    test('a date amount outranks a weekday one after the import', () {
      final plan = LearningPlan.fromJson(
        legacy(
          weekdays: {DateTime.tuesday: 3},
          dates: {'2026-03-03': 7},
        ),
      );
      final tuesday = Day.of(DateTime(2026, 3, 3));
      expect(PlanAskReference.forItem(plan.items.first, plan, _info(tuesday)), 7);
    });

    test('a zero is an answer, not an omission', () {
      final plan = LearningPlan.fromJson(legacy(weekdays: {DateTime.tuesday: 0}));
      final tuesday = Day.of(DateTime(2026, 3, 3));
      expect(PlanAskReference.forItem(plan.items.first, plan, _info(tuesday)), 0);
    });

    test("an item's own row wins a tie with the plan's imported one", () {
      final plan = LearningPlan.fromJson(
        legacy(
          weekdays: {DateTime.tuesday: 3},
          items: [
            {
              'id': 'i1',
              'nodeId': 'n1',
              'when': [
                {'kind': 'weekday', 'amount': 5, 'weekday': DateTime.tuesday},
              ],
            },
          ],
        ),
      );
      final tuesday = Day.of(DateTime(2026, 3, 3));
      // The plan's own table says 3; the item speaks for itself and says 5.
      expect(DayAmount.of(plan, _info(tuesday)), 3);
      expect(PlanAskReference.forItem(plan.items.first, plan, _info(tuesday)), 5);
    });

    test('a plan with no maps is returned as it was', () {
      final json = legacy();
      final plan = LearningPlan.fromJson(json);
      expect(plan.items.every((i) => i.when.rows.isEmpty), isTrue);
    });

    test('the maps are written back as rows, and the old keys are gone', () {
      final plan = LearningPlan.fromJson(legacy(weekdays: {DateTime.tuesday: 3}));
      final json = plan.toJson();
      expect(
        json.keys,
        isNot(contains('weekdayAmounts')),
        reason: 'the format stops carrying a field it can no longer explain',
      );
      expect(plan.when.byWeekday, {DateTime.tuesday: 3});

      // Reading the written file gives the same answers, with no second copy of
      // the row in the item's own table: the import is idempotent.
      final back = LearningPlan.fromJson(json);
      expect(back.when.byWeekday, {DateTime.tuesday: 3});
      final tuesday = Day.of(DateTime(2026, 3, 3));
      expect(PlanAskReference.forItem(back.items.first, back, _info(tuesday)), 3);
    });
  });
}

DayInfo _info(Day day) => DayInfo(
  day: day,
  weekday: day.weekday,
  dayOfMonth: day.midnight.day,
);
