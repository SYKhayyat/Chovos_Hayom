import 'package:chovos_model/chovos_model.dart' as model;

import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_rate.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// **Where the plan stands, read by both models** (`comtai` #3, step 5).
///
/// `PlanRate.of` is the app's answer to "how far in, how fast, and when does it end". The package
/// answers the same question in `standingFor`, and this file compares them field by field before
/// anything in `lib/` is flipped — the order every other crossing took, because a rate that
/// differs by one is a plan screen that tells a user a different story than the calendar does.
///
/// **The two figures the app shows and the package now reports**: a whole-window average and a
/// recent one. Neither is redundant. A plan that started well and stopped is behind today and
/// ahead on average; a three-day-old plan has a seven-day window three days wide, which is why the
/// span travels with the rate instead of being assumed from the window size.
const sefer = 'shabbos';
const planId = 'p';

var _seq = 0;

final today = Day.of(DateTime.utc(2026, 3, 20));
const shabbosNode = CatalogNode(
  id: sefer,
  parentId: null,
  name: 'Shabbos',
  kind: NodeKind.leaf,
  unitCount: 63,
  unitOffset: 2,
  unitLabel: UnitLabel.daf,
);
final catalog = Catalog(const [shabbosNode]);
const perekMap = PerekMap(node: shabbosNode, starts: [2, 13, 17, 26]);
PerekMap? perakimOf(String nodeId) => nodeId == sefer ? perekMap : null;

/// A mark [daysAgo] days before [today], on a printed unit number.
LearningEvent mark(
  int unit,
  int daysAgo, {
  EventAction action = EventAction.done,
  String? plan = planId,
}) {
  final at = (today - daysAgo).midnight;
  return LearningEvent(
    id: 'e${_seq++}',
    profileId: 'me',
    nodeId: sefer,
    unitIndex: unit,
    action: action,
    occurredAt: at,
    loggedAt: at,
    planId: plan,
  );
}

/// [count] dapim done [daysAgo] days ago, starting at printed unit 2.
List<LearningEvent> dapim(int count, int daysAgo) => [
  for (var i = 0; i < count; i++) mark(2 + i, daysAgo),
];

LearningPlan appPlan({
  RecurrenceRule rule = const DailyRule(),
  int unitsPerDay = 5,
  Day? startDay,
  List<PlanItem>? items,
}) => LearningPlan(
  id: planId,
  name: 'plan',
  unitsPerDay: unitsPerDay,
  startDay: startDay,
  assignments: [PlanAssignment(id: 'a', rule: rule)],
  items: items ?? const [PlanItem(id: 'i1', nodeId: sefer)],
);

model.Standing packageStanding(
  LearningPlan plan,
  Day asOf, {
  List<LearningEvent> events = const [],
  int? recentDays = 7,
}) {
  final converted = PlanToModel.of(plan, catalog, perakim: perakimOf);
  return model.standingFor(
    plan: converted,
    log: LogToModel.of(events, catalog),
    sefers: SeferIndexOf.of(catalog, perakim: perakimOf),
    kinds: const model.DayKinds(),
    asOf: PlanToModel.dayOf(asOf.midnight),
    recentDays: recentDays,
  );
}

void main() {
  setUp(() => _seq = 0);

  /// Every number the screen reads, on one day, from both models.
  ///
  /// Compared as `toStringAsFixed(6)` where a rate can be a fraction: two doubles that agree to
  /// within float noise are the same answer, and an `equals` on them would fail for a different
  /// reason than a real disagreement.
  void same(
    LearningPlan plan, {
    List<LearningEvent> events = const [],
    int days = 6,
    bool fromStart = false,
  }) {
    for (var i = 0; i < days; i++) {
      final asOf = today + i;
      // The app asks through the same door production gives it (`PlanAsks.amountFor`); a boundary's
      // ask is the rest of the perek, and a flat rate would be a different question.
      final app = PlanRate.of(
        plan,
        catalog,
        LogToModel.of(events, catalog),
        asOf,
        perakim: perakimOf,
      );
      final pkg = packageStanding(plan, asOf, events: events);
      final where = 'on $asOf';

      if (fromStart) {
        expect(app.isEmpty, isFalse, reason: 'the comparison is not vacuous — $where');
      }
      expect(app.done, pkg.doneUnits, reason: 'done $where');
      expect(app.total, pkg.totalUnits, reason: 'total $where');
      expect(app.activeDays, pkg.activeDays, reason: 'active days $where');
      expect(
        app.askedPerDay?.toStringAsFixed(6),
        pkg.askedPerDay?.toStringAsFixed(6),
        reason: 'asked per day $where',
      );
      expect(
        app.averagePerDay?.toStringAsFixed(6),
        pkg.ratePerDay?.toStringAsFixed(6),
        reason: 'average per day $where',
      );
      expect(
        app.recentPerDay?.toStringAsFixed(6),
        pkg.recentPerDay?.toStringAsFixed(6),
        reason: 'recent per day $where',
      );
      expect(app.recentDays, pkg.recentDays, reason: 'recent span $where');
    }
  }

  test('a plan from its start date, worked on every day', () {
    final plan = appPlan(startDay: today - 10);
    same(plan, events: dapim(5, 1), fromStart: true);
  });

  test('a plan with no start day, its window found from the first mark', () {
    final plan = appPlan(unitsPerDay: 4);
    same(plan, events: [...dapim(4, 9), ...dapim(4, 2)], fromStart: true);
  });

  test('a plan that asks on some days only', () {
    // Shabbos only: the denominator counts asking days, or a plan kept up perfectly reads as a
    // seventh of itself.
    final plan = appPlan(rule: const WeekdayRule(weekdays: {DateTime.saturday}), unitsPerDay: 3);
    same(plan, events: [mark(2, 7), mark(3, 7)], fromStart: true);
  });

  test('a plan that started well and stopped', () {
    // The case the two rates exist for: ahead on the whole window, behind on the recent one.
    final plan = appPlan(startDay: today - 20);
    same(plan, events: [...dapim(6, 18), ...dapim(6, 17)], fromStart: true);
  });

  test('an un-tick takes its unit-day with it (F11)', () {
    // Five ticked and four taken back is a pace of one, not five: the numerator reads the last
    // word on a unit that day, so a duplicate tap cannot make a plan look as though it is flying.
    final plan = appPlan(startDay: today - 10);
    same(
      plan,
      events: [
        mark(2, 3),
        mark(3, 3),
        mark(4, 3),
        mark(4, 3, action: EventAction.undone),
        mark(5, 3),
        mark(5, 3, action: EventAction.undone),
      ],
      fromStart: true,
    );
  });

  test('a plan whose step has a boundary', () {
    final plan = appPlan(
      startDay: today - 5,
      items: const [PlanItem(id: 'i1', nodeId: sefer, until: PlanToModel.perekBoundary)],
    );
    same(plan, events: dapim(3, 2), fromStart: true);
  });

  test('a plan nobody has worked on keeps its counts and reports no rate', () {
    // A real state, and a different sentence from "you have done nothing": the totals are true,
    // and there is no window to average over. Both models must say null rather than zero.
    final plan = appPlan(startDay: today + 5);
    final app = PlanRate.of(plan, catalog, LogToModel.of(const [], catalog), today);
    final pkg = packageStanding(plan, today);
    expect(app.averagePerDay, isNull);
    expect(pkg.ratePerDay, isNull);
    expect(app.total, pkg.totalUnits);
    expect(app.done, pkg.doneUnits);
  });

  test('a plan that names no sefer cannot be asked at all', () {
    // **A refusal, not a divergence.** `PlanRate` has a flag for this shape (`coversNothing`, kept
    // apart from `total == null` because one means "you have no page to put a rate on" and the other
    // means "there is no end to count to"). The package goes further and refuses the plan outright:
    // a rate with no page under it was an artefact of the creation flow, never a real state (`S19`
    // makes it old files only), so the conversion is where it stops rather than producing a
    // standing for something that does not exist. The app keeps the flag for the screens that may
    // still hold such a row.
    final plan = appPlan(items: const []);
    final app = PlanRate.of(plan, catalog, LogToModel.of(const [], catalog), today);
    expect(app.isEmpty, isTrue);
    expect(app.done, 0);
    expect(() => packageStanding(plan, today), throwsStateError);
  });
}
