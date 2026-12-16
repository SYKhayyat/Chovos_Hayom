import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/core/planner_dates.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/usecases/day_amount.dart';
import 'package:chovos_hayom/domain/usecases/day_ledger.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'plan_ask_reference.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// `R25` — a plan whose day is "the rest of the perek", read with the log in
/// hand, and its one real consumer, the day ledger.
///
/// What is pinned here: the boundary is the **base** of the plan's own table
/// (a narrower row still wins, `R3`), the position is read from **before** the
/// day (a tick today must not shrink the ask, `R26`), and every way the answer
/// cannot be known falls back to the stated rate rather than to 0 or a throw —
/// because a boundary is a promise about the learner, while a missing map is a
/// fact about the data (`F2`).
final today = Day.of(DateTime.utc(2026, 3, 10));

var _seq = 0;

LearningEvent ev(int unit, int daysAgo, {String planId = 'p'}) => LearningEvent(
  id: 'e${_seq++}',
  profileId: 'me',
  nodeId: 'sefer',
  unitIndex: unit,
  action: EventAction.done,
  occurredAt: (today - daysAgo).midnight,
  loggedAt: (today - daysAgo).midnight,
  planId: planId,
);

/// Berachos as the catalog knows it: 63 dapim from daf 2, perek starts at
/// 2, 13, 17, 26, 30, 35, 45, 51, 54 (reals from `perakim.json`).
const leaf = CatalogNode(
  id: 'sefer',
  parentId: null,
  name: 'Berachos',
  kind: NodeKind.leaf,
  unitCount: 63,
  unitOffset: 2,
);

final catalog = Catalog([leaf]);

const perekMap = PerekMap(
  node: leaf,
  starts: [2, 13, 17, 26, 30, 35, 45, 51, 54],
);

LearningPlan plan({
  List<PlanItem> items = const [],
  String? until = 'perek',
  int perDay = 5,
  WhenTable when = WhenTable.empty,
}) => LearningPlan(
  id: 'p',
  name: 'P',
  unitsPerDay: perDay,
  until: until,
  when: when,
  assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
  items: items,
);

int ask(
  LearningPlan p,
  List<LearningEvent> events, {
  PerekMap? Function(String)? perakim = defaultPerakim,
}) => PlanAskReference.amountFor(
  plan: p,
  day: today,
  info: dayInfoFor(today),
  catalog: catalog,
  fold: FoldLog.fold(events),
  perakim: perakim,
);

PerekMap? defaultPerakim(String nodeId) => nodeId == leaf.id ? perekMap : null;

List<LedgerUnit> ledger(
  LearningPlan p,
  List<LearningEvent> events, {
  PerekMap? Function(String)? perakim = defaultPerakim,
}) => DayLedger.unitsFor(
  p,
  catalog,
  FoldLog.fold(events),
  today,
  // The amount is the reference's, and the perek table is the one this file passes: the
  // ledger no longer composes its own.
  ask: (plan, day) => PlanAskReference.amountFor(
    plan: plan,
    day: day,
    info: dayInfoFor(day),
    catalog: catalog,
    fold: FoldLog.fold(events),
    perakim: perakim,
  ),
  modelLog: LogToModel.of(events, catalog),
  // The perek table the reference reads, given to the ledger as well: without it the plan has no
  // boundary row and the ledger falls back to the rate — two different plans, compared by mistake.
  perakim: perakim,
);

PlanItem item({
  int? start,
  int? end,
  bool wraps = false,
  String? node = 'sefer',
}) => PlanItem(id: 'i1', nodeId: node!, startUnit: start, endUnit: end, wrapsRange: wraps);

void main() {
  setUp(() => _seq = 0);

  group('without a boundary the answer is the plan table', () {
    test('exactly what DayAmount.of says', () {
      final p = plan(until: null);
      expect(ask(p, []), DayAmount.of(p, dayInfoFor(today)));
      expect(ask(p, [ev(2, 1), ev(3, 1)]), 5);
    });
  });

  group('the step in hand answers before the plan (R3)', () {
    /// The plan's rate is a fallback, not the answer, once a step says something.
    int askOn(LearningPlan p, Day day, [List<LearningEvent> events = const []]) =>
        PlanAskReference.amountFor(
          plan: p,
          day: day,
          info: dayInfoFor(day),
          catalog: catalog,
          fold: FoldLog.fold(events),
          perakim: defaultPerakim,
        );

    test('a step with its own weekday row beats the plan rate', () {
      // The plan asks 5 a day; its step asks 2 on Fridays. The ledger has always
      // ticked the step (`DayAmount.forItem`), so a reader that answered 5 was
      // measuring a number nobody was asked for.
      const p = LearningPlan(
        id: 'p',
        name: 'P',
        unitsPerDay: 5,
        assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
        items: [
          PlanItem(
            id: 'i1',
            nodeId: 'sefer',
            when: WhenTable([
              WhenRow(
                kind: WhenKind.weekday,
                amount: 2,
                weekday: DateTime.friday,
              ),
            ]),
          ),
        ],
      );
      final friday = Day.of(DateTime.utc(2026, 3, 13));
      expect(friday.weekday, DateTime.friday);
      expect(askOn(p, friday), 2);
      // And a day the step says nothing about still inherits the plan's rate.
      expect(askOn(p, friday + 1), 5);
    });

    test('a step in hand that is a review does not answer for the plan', () {
      // What a review asks is the set the log says is due (`R21`), and the plan's own
      // learning carries on beside it — a cell that read 0 because the review is what
      // comes next would hide the day's work.
      final p = LearningPlan(
        id: 'p',
        name: 'P',
        unitsPerDay: 5,
        assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
        items: [
          PlanItem.review(id: 'rev', ofPlanId: 'p', windows: const [7]),
        ],
      );
      expect(askOn(p, today), 5);
    });
  });

  group('a boundary said on the step, not the plan', () {
    // `R3`'s order applied to `R25`: the step in hand is the more specific
    // statement, so its boundary speaks and the plan's does not. This is what lets
    // one sefer in a chain finish its perakim while its neighbours keep a rate.
    LearningPlan chain({String? planUntil, String? stepUntil}) => LearningPlan(
      id: 'p',
      name: 'chain',
      unitsPerDay: 5,
      until: planUntil,
      assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
      items: [PlanItem(id: 'i1', nodeId: 'sefer', until: stepUntil)],
    );

    test('a step with no boundary of its own inherits the plan´s', () {
      final events = [for (var u = 2; u <= 12; u++) ev(u, 1)];
      expect(ask(chain(planUntil: 'perek'), events), 4);
    });

    test('a step that names one speaks even when the plan names none', () {
      // Position 13 is the start of perek 2, which runs 13..16.
      final events = [for (var u = 2; u <= 12; u++) ev(u, 1)];
      expect(ask(chain(stepUntil: 'perek'), events), 4);
    });

    test('and a plan that names a boundary is not overruled by silence', () {
      // The step says nothing here, so the plan's flag is still the one in force —
      // the row precedence is "the step speaks first", not "the step always wins".
      final events = [for (var u = 2; u <= 12; u++) ev(u, 1)];
      expect(ask(chain(planUntil: 'perek', stepUntil: null), events), 4);
    });
  });

  group('the rest of the perek', () {
    test('the day the learner finishes perek 1 asks for the rest of perek 2', () {
      // Units 2..12 done yesterday → position 13 = the start of perek 2,
      // which ends at 16 → four units.
      final events = [for (var u = 2; u <= 12; u++) ev(u, 1)];
      final p = plan(items: [item()]);
      expect(ask(p, events), 4);
    });

    test('a tick made *today* does not move the position (R26)', () {
      // Unit 13 done today, before the user asks what is left: it must still be
      // counted as inside perek 2, or the number shrinks under the finger.
      final events = [
        for (var u = 2; u <= 12; u++) ev(u, 1),
        ev(13, 0),
      ];
      expect(ask(plan(items: [item()]), events), 4);
      // But the same unit done yesterday has moved the plan on: position 14, and
      // perek 2 runs 13..16.
      final moved = [
        for (var u = 2; u <= 13; u++) ev(u, 1),
      ];
      expect(ask(plan(items: [item()]), moved), 3);
    });

    test('an unloaded catalog is not a finished plan', () {
      // The hazard `PlanAsks` is built around: every reader that shows a number
      // reaches here, and a catalog that has not loaded resolves no node — which
      // looks exactly like "done". `0` would tell the learner he owes nothing.
      final p = plan(items: [item()]);
      expect(
        PlanAskReference.amountFor(
          plan: p,
          day: today,
          info: dayInfoFor(today),
          catalog: Catalog(const []),
          fold: FoldLog.fold([for (var u = 2; u <= 64; u++) ev(u, 1)]),
          perakim: defaultPerakim,
        ),
        p.unitsPerDay,
        reason: 'unreadable is not finished',
      );
    });

    test('nothing left asks nothing', () {
      final events = [for (var u = 2; u <= 64; u++) ev(u, 1)];
      expect(ask(plan(items: [item()]), events), 0);
    });

    test('a wrapping range keeps asking past its own end (R6)', () {
      // Position 14 (13 done yesterday) inside a range of 13..14 that wraps: the
      // perek has 3 left and none of the range's own end stops it.
      final p = plan(items: [item(start: 13, end: 14, wraps: true)]);
      expect(ask(p, [ev(13, 1)]), 3);
    });

    test('a narrowed range clamps to itself (R26)', () {
      // Units 13..15 only, position 14: the perek asks 3, the range has 2 left.
      final p = plan(items: [item(start: 13, end: 15)]);
      expect(ask(p, [ev(13, 1)]), 2);
    });
  });

  group('the plan table still speaks first (R3)', () {
    test('a weekday row beats the boundary', () {
      // 2026-03-10 is a Tuesday, so a Tuesday row of 1 is the day's answer — the
      // boundary never gets a say.
      final tuesday = WhenTable.ofParts(weekdays: {DateTime.tuesday: 1});
      final p = plan(when: tuesday, items: [item()]);
      expect(ask(p, [ev(2, 1), ev(3, 1)]), 1);
      // The same plan with the row on the wrong day falls through to the boundary.
      final monday = WhenTable.ofParts(weekdays: {DateTime.monday: 1});
      expect(ask(plan(when: monday, items: [item()]), [ev(2, 1), ev(3, 1)]), 9);
    });

    test('an add row sits on top of the boundary', () {
      final addTwo = WhenTable([
        WhenRow(kind: WhenKind.date, amount: 2, date: today.midnight, add: true),
      ]);
      final p = plan(when: addTwo, items: [item()]);
      expect(ask(p, [ev(2, 1), ev(3, 1)]), 11, reason: '9 left in perek 1, plus 2');
    });
  });

  group('when the answer cannot be known', () {
    test('a sefer with no map falls back to the stated rate', () {
      expect(ask(plan(items: [item()]), [], perakim: (_) => null), 5);
      expect(ask(plan(items: [item()]), [], perakim: null), 5);
    });

    test('a boundary name this build cannot read falls back too', () {
      expect(ask(plan(until: 'daf', items: [item()]), [ev(2, 1)]), 5);
    });

    test('and a plan that never named a sefer is undescribed, not finished', () {
      expect(ask(plan(until: 'perek'), []), 5);
    });

    test('and a plan whose position is outside every mapped range does', () {
      // Two sefers: the first is finished, the second has no map.
      final second = item(node: 'other');
      const other = CatalogNode(
        id: 'other',
        parentId: null,
        name: 'Other',
        kind: NodeKind.leaf,
        unitCount: 20,
        unitOffset: 1,
      );
      final p = LearningPlan(
        id: 'p',
        name: 'P',
        unitsPerDay: 5,
        until: 'perek',
        flowsToNextItem: true,
        assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
        items: [item(end: 64), second],
      );
      final both = Catalog([leaf, other]);
      // The first range is finished, the next one still has work but no map — so
      // the rate is all the plan can honestly say, not 0.
      final events = [for (var u = 2; u <= 64; u++) ev(u, 1)];
      final answered = PlanAskReference.amountFor(
        plan: p,
        day: today,
        info: dayInfoFor(today),
        catalog: both,
        fold: FoldLog.fold(events),
        perakim: (id) => id == 'other' ? null : perekMap,
      );
      expect(answered, 5);
    });
  });

  group('the ledger a boundary produces', () {
    test('offers exactly the rest of the perek, from the position', () {
      final events = [for (var u = 2; u <= 12; u++) ev(u, 1)];
      final rows = ledger(plan(items: [item()]), events);
      expect(rows, hasLength(4));
      expect(rows.map((r) => r.unitIndex), [13, 14, 15, 16]);
    });

    test('the rows are the next units, never the ones already ticked', () {
      // `R9` in its plainest form: a day's list is today's work. A ledger that
      // walked from the range's start would offer daf 2 again forty dapim later.
      final rows = ledger(plan(items: [item()], until: null), [ev(2, 1)]);
      expect(rows, hasLength(5));
      expect(rows.map((r) => r.unitIndex).take(2), [3, 4]);
    });
  });
}