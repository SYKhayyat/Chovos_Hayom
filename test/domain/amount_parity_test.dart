import 'package:chovos_model/chovos_model.dart' as model;

import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/core/planner_dates.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'plan_ask_reference.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// **The app's answer and the package's, side by side on the same day** (`comtai` #3, step 5).
///
/// `PlanAskReference.amountFor` is the app's door for "how much does this plan ask today". Step 5 hands
/// that question to the package, and this file is the evidence that the hand-over is not a
/// change of answer: the app's reader and the package's `askFor`, given the same plan, the same
/// log and the same day, are compared over the shapes a plan can take.
///
/// **One difference is deliberately kept**, and stated rather than hidden: a plan with **no
/// steps** is its own table (`DayAmount.of`), and the package needs a sefer to have a scope at
/// all. Those plans keep the app's cheap path — the last case below asserts both answers and
/// the reason they are allowed to differ.
const sefer = 'shabbos';
const otherSefer = 'yoma';
const planId = 'p';

var _seq = 0;

final today = Day.of(DateTime.utc(2026, 3, 1));
const shabbosNode = CatalogNode(
  id: sefer,
  parentId: null,
  name: 'Shabbos',
  kind: NodeKind.leaf,
  unitCount: 63,
  unitOffset: 2,
  unitLabel: UnitLabel.daf,
);
const yomaNode = CatalogNode(
  id: otherSefer,
  parentId: null,
  name: 'Yoma',
  kind: NodeKind.leaf,
  unitCount: 20,
  unitOffset: 2,
  unitLabel: UnitLabel.daf,
);
final catalog = Catalog(const [shabbosNode, yomaNode]);
const perekMap = PerekMap(node: shabbosNode, starts: [2, 13, 17, 26]);

PerekMap? perakimOf(String nodeId) => nodeId == sefer ? perekMap : null;

List<LearningEvent> marks({int from = 2, int to = 0, String? nodeId}) => [
  for (var unit = from; unit <= to; unit++)
    LearningEvent(
      id: 'e${_seq++}',
      profileId: 'me',
      nodeId: nodeId ?? sefer,
      unitIndex: unit,
      action: EventAction.done,
      occurredAt: (today - 1).midnight,
      loggedAt: (today - 1).midnight,
      planId: planId,
    ),
];

LearningPlan appPlan({
  RecurrenceRule rule = const DailyRule(),
  int unitsPerDay = 7,
  WhenTable when = WhenTable.empty,
  String? until,
  List<PlanItem>? items,
  bool flows = false,
  PlanPacing pacing = const AmountPerDay(7),
}) => LearningPlan(
  id: planId,
  name: 'plan',
  unitsPerDay: unitsPerDay,
  until: until,
  when: when,
  flowsToNextItem: flows,
  pacing: pacing,
  assignments: [PlanAssignment(id: 'a', rule: rule)],
  items: items ?? const [PlanItem(id: 'i1', nodeId: sefer)],
);

/// What the app says, through the door every display reader uses.
int appAmount(
  LearningPlan plan,
  Day day, {
  Set<String> dayTypes = const {},
  List<LearningEvent> events = const [],
}) => PlanAskReference.amountFor(
  plan: plan,
  day: day,
  info: dayInfoFor(day),
  catalog: catalog,
  fold: FoldLog.fold(events),
  perakim: perakimOf,
  dayTypes: dayTypes,
);

/// What the package says, summed over the steps the app's amount covers.
///
/// Review steps are left out on purpose: what a review asks is the set the log says is due
/// (`R21`), the ledger reads it per unit, and the app's own `PlanAsk` deliberately does not
/// answer for the plan with it — see the review case below, which pins that reading.
int packageAmount(
  LearningPlan plan,
  Day day, {
  Set<String> dayTypes = const {},
  List<LearningEvent> events = const [],
}) {
  final converted = PlanToModel.of(plan, catalog, perakim: perakimOf);
  final log = LogToModel.of(events, catalog);
  final sefers = SeferIndexOf.of(catalog, perakim: perakimOf);
  final kinds = model.DayKinds([
    for (final kind in dayTypes)
      model.DayKindAssignment(
        kindId: kind,
        from: const model.Day(0),
        to: const model.Day(100000),
      ),
  ]);
  var total = 0;
  for (final item in converted.items) {
    if (item.scope is model.ReviewScope) continue;
    final ask = model.askFor(
      plan: converted,
      item: item,
      day: PlanToModel.dayOf(day.midnight),
      kinds: kinds,
      log: log,
      sefers: sefers,
      plans: model.PlanIndex([converted]),
      withSpillover: false,
    );
    if (ask is model.AskCount) total += ask.units;
  }
  return total;
}

void main() {
  setUp(() => _seq = 0);

  /// Both answers on a run of days, and the failure names the plan and the day.
  void same(
    LearningPlan plan, {
    List<LearningEvent> events = const [],
    Set<String> Function(Day)? kindsOn,
    int days = 14,
  }) {
    for (var i = 0; i < days; i++) {
      final day = today + i;
      final kinds = kindsOn?.call(day) ?? const <String>{};
      expect(
        appAmount(plan, day, dayTypes: kinds, events: events),
        packageAmount(plan, day, dayTypes: kinds, events: events),
        reason: 'on $day the two models disagree',
      );
    }
  }

  test('a plain rate', () {
    same(appPlan());
    expect(appAmount(appPlan(), today), 7, reason: 'and the comparison is not vacuous');
  });

  test('a weekday row beats the rate', () {
    final plan = appPlan(
      when: const WhenTable([
        WhenRow(kind: WhenKind.weekday, amount: 2, weekday: DateTime.friday),
      ]),
    );
    same(plan);
    expect(appAmount(plan, today + 5), 2, reason: 'a Friday');
  });

  test('a step that keeps its own pace (R3)', () {
    final plan = appPlan(
      items: const [
        PlanItem(
          id: 'i1',
          nodeId: sefer,
          when: WhenTable([WhenRow(kind: WhenKind.any, amount: 3)]),
        ),
      ],
    );
    same(plan);
    expect(appAmount(plan, today), 3, reason: 'the step answers, not the plan');
  });

  test('an added row is added to the base', () {
    final plan = appPlan(
      when: const WhenTable([
        WhenRow(kind: WhenKind.weekday, amount: 1, weekday: DateTime.sunday, add: true),
      ]),
    );
    same(plan);
    expect(appAmount(plan, today), 8, reason: 'a Sunday: seven, plus one');
  });

  test('a kind of day is supplied, not guessed (R15)', () {
    final plan = appPlan(
      when: const WhenTable([
        WhenRow(kind: WhenKind.dayType, amount: 2, dayType: 'bein-hazmanim'),
      ]),
    );
    Set<String> kindsOn(Day day) => day.ordinal.isEven ? {'bein-hazmanim'} : const {};
    for (var i = 0; i < 14; i++) {
      final day = today + i;
      expect(
        appAmount(plan, day, dayTypes: kindsOn(day)),
        packageAmount(plan, day, dayTypes: kindsOn(day)),
        reason: 'on $day',
      );
    }
    expect(appAmount(plan, today, dayTypes: const {'bein-hazmanim'}), 2);
  });

  test('a boundary asks the rest of the perek (R25)', () {
    // Two dapim learned of the first perek, so the third is due and perek 1 runs to daf 12.
    final events = marks(to: 3);
    final plan = appPlan(until: PlanToModel.perekBoundary);
    // Dapim 4..12, which is nine dapim: the perek runs from daf 2 to daf 12.
    expect(appAmount(plan, today, events: events), 9);
    expect(packageAmount(plan, today, events: events), 9);
  });

  test('a boundary on a step, with the plan as fallback', () {
    final plan = appPlan(
      items: const [PlanItem(id: 'i1', nodeId: sefer, until: PlanToModel.perekBoundary)],
    );
    final events = marks(from: 2, to: 12);
    // Daf 13 begins the second perek, which runs to 16.
    expect(appAmount(plan, today, events: events), 4);
    expect(packageAmount(plan, today, events: events), 4);
  });

  test('a chain: the step in hand answers, and the next one waits', () {
    final plan = appPlan(
      flows: true,
      items: const [
        PlanItem(id: 'i1', nodeId: sefer),
        PlanItem(id: 'i2', nodeId: otherSefer),
      ],
    );
    same(plan);
    expect(appAmount(plan, today), 7, reason: 'the first sefer, not both');
    // All of Shabbos learned: the ask moves to Yoma, which asks the same seven.
    final done = marks(from: 2, to: 64);
    expect(appAmount(plan, today, events: done), 7);
    expect(packageAmount(plan, today, events: done), 7);
  });

  test('a chain with the flow off stops at its first step', () {
    final plan = appPlan(
      items: const [
        PlanItem(id: 'i1', nodeId: sefer),
        PlanItem(id: 'i2', nodeId: otherSefer),
      ],
    );
    same(plan);
  });

  test('a review step in hand leaves the plan\'s own amount standing (R21)', () {
    final plan = appPlan(
      items: [
        const PlanItem(id: 'i1', nodeId: sefer),
        PlanItem.review(id: 'rev', ofPlanId: planId, windows: const [7]),
      ],
    );
    // Nothing learned: the node step is in hand either way.
    expect(appAmount(plan, today), packageAmount(plan, today));
  });

  test('a finished sefer: the package says nothing, the app still says its rate', () {
    // **A difference the adoption closes, recorded while it is still a difference.** All 63
    // dapim of Shabbos are learned, so no day of this plan has anything to give: the ledger
    // offers no row (`DayLedger` walks the ranges) while the app's own reader answers seven.
    // Two answers to one question is the class of bug this whole effort exists to remove —
    // and here the package's is the one the screen already shows.
    final plan = appPlan();
    final events = marks(from: 2, to: 64);
    expect(appAmount(plan, today, events: events), 7, reason: 'the stated rate');
    expect(
      packageAmount(plan, today, events: events),
      0,
      reason: 'a scope with nothing left asks nothing',
    );
  });

  test('a printed unit number becomes the package\'s index', () {
    // Shabbos is printed from daf ב, so printed 13 is index 12 — the shift every mark, range
    // and boundary crosses exactly once.
    expect(PlanToModel.unitIndexOf(2, sefer, catalog), 1);
    expect(PlanToModel.unitIndexOf(13, sefer, catalog), 12);
    expect(
      PlanToModel.unitIndexOf(13, 'not-in-this-build', catalog),
      13,
      reason: 'an absent sefer keeps its number rather than being shifted by a guess',
    );
  });

  test('a plan with no steps is its own table, and keeps the app\'s path', () {
    // **The one difference kept on purpose.** The package needs a sefer to have a scope, and
    // a plan with no steps has none — it is a rate the user stated about nothing in
    // particular, which the app answers from its own table without reading the log. A rate
    // with no page to put it on is a shape the editor no longer creates (`S19`), so this is
    // old files only, and converting it would invent a sefer it never named.
    const plan = LearningPlan(
      id: planId,
      name: 'days only',
      unitsPerDay: 4,
      assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
    );
    expect(appAmount(plan, today), 4, reason: 'the stated rate');
    expect(
      () => PlanToModel.of(plan, catalog, perakim: perakimOf),
      throwsStateError,
      reason: 'there is no sefer to convert, and the conversion says so',
    );
  });
}
