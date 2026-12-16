import 'package:chovos_model/chovos_model.dart' as model;

import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/model_to_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// **Does the app's plan carry everything the package's does?** (`comtai` #3, step 9a)
///
/// `PlanToModel` is the way out and `PlanFromModel` the way back. Step 9 of the plan is the app
/// *holding* a `model.Plan` instead of a `LearningPlan`, and the thing that makes that safe to do
/// is this file: a plan that goes out and comes back asks the same amount every day, for every
/// shape the app's own types can express.
///
/// The comparison is the package's answer on both sides — `PlanToModel.of(original)` against
/// `PlanToModel.of(PlanFromModel.of(original))` — which is the strict one **because every reader
/// in the app is the package's now**: two plans the package cannot tell apart are two plans no
/// screen can tell apart either.
var _seq = 0;

final today = Day.of(DateTime.utc(2026, 3, 1));
final month = [for (var i = 0; i < 32; i++) today + i];

const shabbosNode = CatalogNode(
  id: 'shabbos',
  parentId: null,
  name: 'Shabbos',
  kind: NodeKind.leaf,
  unitCount: 63,
  unitOffset: 2,
);

const yomaNode = CatalogNode(
  id: 'yoma',
  parentId: null,
  name: 'Yoma',
  kind: NodeKind.leaf,
  unitCount: 20,
  unitOffset: 2,
);

final catalog = Catalog(const [shabbosNode, yomaNode]);
const perekMap = PerekMap(node: shabbosNode, starts: [2, 13, 17, 26]);

PerekMap? _perakim(String nodeId) => nodeId == 'shabbos' ? perekMap : null;

LearningPlan appPlan({
  String id = 'p',
  RecurrenceRule rule = const DailyRule(),
  int unitsPerDay = 7,
  WhenTable when = WhenTable.empty,
  String? until,
  List<PlanItem>? items,
  bool flows = false,
  List<PlanOverride> overrides = const [],
  PlanPacing pacing = const AmountPerDay(1),
  SpilloverMode spillover = SpilloverMode.ignore,
  Day? startDay,
}) => LearningPlan(
  id: id,
  name: 'Shabbos',
  unitsPerDay: unitsPerDay,
  until: until,
  when: when,
  spillover: spillover,
  items: items ?? const [PlanItem(id: 'i1', nodeId: 'shabbos')],
  flowsToNextItem: flows,
  overrides: overrides,
  assignments: [PlanAssignment(id: 'a', rule: rule, targetNodeId: 'shabbos')],
  pacing: pacing,
  startDay: startDay,
);

model.Plan converted(LearningPlan plan) =>
    PlanToModel.of(plan, catalog, perakim: _perakim);

/// What the package says [plan] asks on [day]: every step that is not a review, summed — the
/// package's own "does it fire, and with how much".
int asksOf(LearningPlan plan, Day day, {List<LearningEvent> events = const []}) {
  final planModel = converted(plan);
  var total = 0;
  for (final item in planModel.items) {
    if (item.scope is model.ReviewScope) continue;
    final ask = model.askFor(
      plan: planModel,
      item: item,
      day: PlanToModel.dayOf(day.midnight),
      kinds: const model.DayKinds([]),
      log: _logOf(events),
      sefers: SeferIndexOf.of(catalog, perakim: _perakim),
      plans: model.PlanIndex([planModel]),
      withSpillover: false,
    );
    if (ask is model.AskCount) total += ask.units;
  }
  return total;
}

model.Log _logOf(List<LearningEvent> events) => model.Log([
  for (final e in events)
    model.Mark(
      id: e.id,
      seq: _seq++,
      seferId: e.nodeId,
      unit: PlanToModel.unitIndexOf(e.unitIndex, e.nodeId, catalog),
      day: PlanToModel.dayOf(e.occurredAt),
      kind: e.action == EventAction.done
          ? model.MarkKind.done
          : model.MarkKind.undone,
      planId: e.planId,
    ),
]);

void main() {
  setUp(() => _seq = 0);

  /// Out and back, asked on every day of a month that has a whole Shabbos in it.
  void survives(String what, LearningPlan plan) {
    final again = PlanFromModel.of(converted(plan), catalog);
    for (final day in month) {
      expect(
        asksOf(again, day),
        asksOf(plan, day),
        reason:
            '$what: the plan that came back asks a different amount on $day '
            '(${asksOf(again, day)} against ${asksOf(plan, day)})',
      );
    }
  }

  group('what comes back asks the same', () {
    test('a plain daily rate', () => survives('daily', appPlan()));

    test('a weekday rule', () {
      survives(
        'Shabbos only',
        appPlan(rule: const WeekdayRule(weekdays: {DateTime.saturday})),
      );
    });

    test('a named date on top of the rate', () {
      survives(
        'a date',
        appPlan(
          when: WhenTable([
            WhenRow(
              kind: WhenKind.date,
              amount: 3,
              date: DateTime.utc(2026, 3, 10),
            ),
          ]),
        ),
      );
    });

    test('a run of days away', () {
      survives(
        'a range',
        appPlan(
          when: WhenTable([
            WhenRow(
              kind: WhenKind.range,
              amount: 1,
              from: DateTime.utc(2026, 3, 8),
              to: DateTime.utc(2026, 3, 14),
            ),
          ]),
        ),
      );
    });

    test('a kind of day', () {
      survives(
        'a day type',
        appPlan(
          when: const WhenTable([
            WhenRow(kind: WhenKind.dayType, amount: 2, dayType: 'yom-tov'),
          ]),
        ),
      );
    });

    test('an adjustment beside a rate', () {
      survives(
        'an add row',
        appPlan(
          when: const WhenTable([
            WhenRow(
              kind: WhenKind.weekday,
              amount: 1,
              weekday: DateTime.friday,
              add: true,
            ),
          ]),
        ),
      );
    });

    test('a day of the month, whose amount is the rate', () {
      // `WhenKind` has no day-of-month member, so this travels as a *firing rule* and the rate
      // answers it — which is the same plan, and the only shape in which that is true.
      survives(
        'the 15th',
        appPlan(rule: const DayOfMonthRule(days: {15})),
      );
    });

    test('a Hebrew day, whose amount is the rate', () {
      survives(
        'a Hebrew day',
        appPlan(rule: const HebrewDayRule(day: 15, month: 7)),
      );
    });

    test('the rest of the perek', () {
      survives('a boundary', appPlan(until: PlanToModel.perekBoundary));
    });

    test('an override window the plan is moved off', () {
      survives(
        'an override',
        appPlan(
          overrides: [
            PlanOverride(
              assignmentId: 'a',
              from: today + 5,
              to: today + 9,
            ),
          ],
        ),
      );
    });

    test('a sub-range, and an open end', () {
      survives(
        'a range',
        appPlan(
          items: const [
            PlanItem(id: 'i1', nodeId: 'shabbos', startUnit: 10, endUnit: 20),
            PlanItem(id: 'i2', nodeId: 'yoma'),
          ],
          flows: true,
        ),
      );
    });

    test('a step with its own deadline', () {
      survives(
        'a step target',
        appPlan(
          items: [
            PlanItem(id: 'i1', nodeId: 'shabbos', finishBy: today + 40),
          ],
        ),
      );
    });

    test('a chain, and the step in hand speaking first', () {
      survives(
        'a chain',
        appPlan(
          items: const [
            PlanItem(id: 'i1', nodeId: 'yoma'),
            PlanItem(id: 'i2', nodeId: 'shabbos'),
          ],
          flows: true,
        ),
      );
    });

    test('a plan that starts later', () {
      survives('a start day', appPlan(startDay: today + 3));
    });
  });

  group('and it comes back as the same plan', () {
    final plan = appPlan(
      items: [
        PlanItem(
          id: 'i1',
          nodeId: 'shabbos',
          label: 'Shabbos',
          startUnit: 10,
          endUnit: 20,
          wrapsRange: true,
          finishBy: today + 40,
        ),
        const PlanItem(id: 'i2', nodeId: 'yoma'),
        PlanItem.review(id: 'i3', ofPlanId: 'p', windows: const [7, 30]),
      ],
      flows: true,
      startDay: today + 2,
      spillover: SpilloverMode.catchUp,
      pacing: FinishBy(today + 90),
    );

    test('the steps, their ranges, labels and deadlines', () {
      final back = PlanFromModel.of(converted(plan), catalog);
      expect(back.items.map((i) => i.id).toList(), ['i1', 'i2', 'i3']);
      expect(back.items.first.nodeId, 'shabbos');
      // Printed units, not indices: the package's `10` is the app's `10 + offset`.
      expect(back.items.first.startUnit, 10);
      expect(back.items.first.endUnit, 20);
      expect(back.items.first.wrapsRange, isTrue);
      expect(back.items.first.finishBy, today + 40);
      expect(back.items[1].endUnit, isNull, reason: 'a whole sefer has no end');
      expect(back.items[2].isReview, isTrue);
      expect(back.items[2].windows, [7, 30]);
    });

    test('the pacing, the start day, the spillover and the chain', () {
      final back = PlanFromModel.of(converted(plan), catalog);
      expect(back.pacing, isA<FinishBy>());
      expect((back.pacing as FinishBy).finishDay, today + 90);
      expect(back.startDay, today + 2);
      expect(back.spillover, SpilloverMode.catchUp);
      expect(back.flowsToNextItem, isTrue);
    });

    test('and the text is the same file', () {
      // The strongest form the pair can have: the *stored* plan is unchanged, so a backup that
      // went through the package and back would import identically.
      //
      // One field is normalised before comparing, and it is the one the package deliberately does
      // not carry: `unitsPerFiring` — "how many units a firing day asks" — is what the package
      // calls a row's amount, so it cannot come back separately from the rate the rows state. Every
      // file the editor writes sets the two to the same number; a file where they disagree is a
      // file the app's own readers already ignore half of.
      String normalised(LearningPlan p) => p
          .toJson()
          .toString()
          .replaceAll(
            RegExp(r'unitsPerFiring: \d+'),
            'unitsPerFiring: X',
          );
      final back = PlanFromModel.of(converted(plan), catalog);
      expect(normalised(back), normalised(plan));
    });
  });

  group('the way back refuses what the app cannot hold, by name', () {
    test('a cycle scope', () {
      final cycle = model.Plan(
        id: 'c',
        name: 'Daf Yomi',
        items: [
          model.Item(
            id: 'i1',
            scope: const model.CycleScope(cycleId: 'daf-yomi', seferId: 'shas'),
          ),
        ],
        rows: [
          model.Row(
            id: 'r0',
            itemId: 'i1',
            when: const model.AnyDay(),
            from: const model.Day(0),
            op: model.RowOp.set,
            amount: const model.CountAmount(1),
          ),
        ],
      );
      expect(
        () => PlanFromModel.of(cycle, catalog),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', contains('cycle')),
        ),
      );
    });

    test('a Hebrew day whose amount is not the rate', () {
      final plan = model.Plan(
        id: 'h',
        name: 'Yoma',
        items: [
          model.Item(id: 'i1', scope: const model.NodeScope(seferId: 'yoma')),
        ],
        rows: [
          model.Row(
            id: 'r0',
            itemId: 'i1',
            when: const model.AnyDay(),
            from: const model.Day(0),
            op: model.RowOp.set,
            amount: const model.CountAmount(1),
          ),
          model.Row(
            id: 'r1',
            itemId: 'i1',
            when: const model.OnHebrewDay(15, month: 7),
            from: const model.Day(0),
            op: model.RowOp.set,
            amount: const model.CountAmount(5),
          ),
        ],
      );
      expect(
        () => PlanFromModel.of(plan, catalog),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('asks 5 on a condition'),
          ),
        ),
      );
    });
  });

  group('the package\'s own plans come back too', () {
    /// A plan written the way the CLI and the document write one: rows for when *and* how
    /// much, a boundary, and a chain.
    model.Plan modelPlan() => model.Plan(
      id: 'm',
      name: 'Shabbos',
      items: [
        model.Item(
          id: 'i1',
          label: 'Shabbos',
          scope: const model.NodeScope(seferId: 'shabbos', endUnit: 63),
        ),
        model.Item(
          id: 'i2',
          scope: const model.ReviewScope(ofPlanId: 'm', windows: [7]),
        ),
      ],
      rows: [
        model.Row(
          id: 'r0',
          itemId: 'i1',
          when: const model.OnWeekday(DateTime.saturday),
          from: const model.Day(0),
          op: model.RowOp.set,
          amount: const model.CountAmount(3),
        ),
        model.Row(
          id: 'r1',
          itemId: 'i2',
          when: const model.OnWeekday(DateTime.saturday),
          from: const model.Day(0),
          op: model.RowOp.set,
        ),
      ],
      pacing: const model.AmountPerDay(3),
      spillover: model.Spillover.slide,
    );

    test('and ask the same every day', () {
      final plan = modelPlan();
      final back = PlanToModel.of(PlanFromModel.of(plan, catalog), catalog,
          perakim: _perakim);
      for (final day in month) {
        final item = back.items.first;
        final before = model.askFor(
          plan: plan,
          item: plan.items.first,
          day: PlanToModel.dayOf(day.midnight),
          kinds: const model.DayKinds([]),
          log: model.Log(const []),
          sefers: SeferIndexOf.of(catalog, perakim: _perakim),
          plans: model.PlanIndex([plan]),
          withSpillover: false,
        );
        final after = model.askFor(
          plan: back,
          item: item,
          day: PlanToModel.dayOf(day.midnight),
          kinds: const model.DayKinds([]),
          log: model.Log(const []),
          sefers: SeferIndexOf.of(catalog, perakim: _perakim),
          plans: model.PlanIndex([back]),
          withSpillover: false,
        );
        expect(
          after.toString(),
          before.toString(),
          reason: 'on $day the round trip changed the ask',
        );
      }
    });
  });
}
