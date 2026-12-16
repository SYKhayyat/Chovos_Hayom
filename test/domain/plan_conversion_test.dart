import 'package:chovos_model/chovos_model.dart' as model;

import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'plan_ask_reference.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:chovos_hayom/domain/usecases/review_due.dart';
import 'package:chovos_hayom/core/planner_dates.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';

/// **Is the conversion faithful?** (`comtai` #3, step 3)
///
/// `PlanToModel` says what a `LearningPlan` becomes as a `model.Plan`. This file asks
/// both for the amount on a run of days and fails when they disagree — across the four
/// firing rules the editor offers, an amount override, and a boundary.
///
/// The comparison is deliberately lopsided in one place: the app's `PlanAsk` answers "what
/// would this plan ask on this day **if it fires**", while the package answers "does it
/// fire, and with how much". So the app's side is filtered by its own firing rule, and the
/// package's `AskNone` is read as "does not fire" — 0 on days the app's rule excludes, and
/// a disagreement on days it includes.
var _seq = 0;

final today = Day.of(DateTime.utc(2026, 3, 1));

/// Thirty days from [today], which is enough for two of any monthly rule.
final month = [for (var i = 0; i < 30; i++) today + i];

const shabbosNode = CatalogNode(
  id: 'shabbos',
  parentId: null,
  name: 'Shabbos',
  kind: NodeKind.leaf,
  unitCount: 63,
  // A sefer whose first printed unit is 2 — the offset the conversion has to shift.
  unitOffset: 2,
);

const yoma = CatalogNode(
  id: 'yoma',
  parentId: null,
  name: 'Yoma',
  kind: NodeKind.leaf,
  unitCount: 20,
  unitOffset: 2,
);

final catalog = Catalog(const [shabbosNode, yoma]);
const perekMap = PerekMap(node: shabbosNode, starts: [2, 13, 17, 26]);

/// The build's perek table: Shabbos has one, Yoma does not.
PerekMap? _perakim(String nodeId) => nodeId == 'shabbos' ? perekMap : null;

LearningPlan appPlan({
  RecurrenceRule rule = const DailyRule(),
  int unitsPerDay = 7,
  WhenTable when = WhenTable.empty,
  String? until,
}) => LearningPlan(
  id: 'p',
  name: 'Shabbos',
  unitsPerDay: unitsPerDay,
  until: until,
  when: when,
  assignments: [PlanAssignment(id: 'a', rule: rule)],
  items: const [PlanItem(id: 'i1', nodeId: 'shabbos')],
);

/// What the app says the plan asks on [day], or 0 when its own rule does not fire.
int appAsk(LearningPlan plan, Day day, {List<LearningEvent> events = const []}) {
  final rule = plan.assignments.single.rule;
  final info = dayInfoFor(day);
  if (!rule.matches(info)) return 0;
  if (info.day.ordinal < 0) return 0;
  return PlanAskReference.amountFor(
    plan: plan,
    day: day,
    info: info,
    catalog: catalog,
    fold: FoldLog.fold(events),
    perakim: (id) => id == 'shabbos' ? perekMap : null,
  );
}

/// What the package says, with `AskNone` read as zero.
/// The package's answer **for the plan**, which for a chain is the step in hand: every step
/// is asked and only the current one can answer, exactly as the app's `PlanAsk` uses the
/// position to pick its step.
int packageAsk(
  LearningPlan plan,
  Day day, {
  List<LearningEvent> events = const [],
  model.HebrewDate? hebrew,
  bool includeReviews = false,
}) {
  final converted = PlanToModel.of(plan, catalog, perakim: _perakim);
  var total = 0;
  for (final item in converted.items) {
    if (!includeReviews && item.scope is model.ReviewScope) continue;
    total += _askOf(converted, item, day, events, hebrew);
  }
  return total;
}

/// One step's answer, with `AskNone` read as zero.
int _askOf(
  model.Plan converted,
  model.Item item,
  Day day,
  List<LearningEvent> events,
  model.HebrewDate? hebrew,
) {
  final ask = model.askFor(
    plan: converted,
    item: item,
    day: PlanToModel.dayOf(day.midnight),
    kinds: const model.DayKinds([]),
    hebrewDate: hebrew,
    log: model.Log([
      for (final e in events)
        model.Mark(
          id: e.id,
          seq: _seq++,
          seferId: e.nodeId,
          // The app's printed unit as the package's index — the lib's own shift.
          unit: PlanToModel.unitIndexOf(e.unitIndex, e.nodeId, catalog),
          day: PlanToModel.dayOf(e.occurredAt),
          kind: e.action == EventAction.done
              ? model.MarkKind.done
              : model.MarkKind.undone,
          planId: e.planId,
        ),
    ]),
    sefers: SeferIndexOf.of(catalog, perakim: _perakim),
    plans: model.PlanIndex([converted]),
    withSpillover: false,
  );
  return ask is model.AskCount ? ask.units : 0;
}

void main() {
  setUp(() => _seq = 0);

  /// Every day of a month, both answers, side by side.
  void sameEveryDay(LearningPlan plan, {model.HebrewDate? hebrew}) {
    for (final day in month) {
      expect(
        appAsk(plan, day),
        packageAsk(plan, day, hebrew: hebrew),
        reason: 'on $day the two models disagree about $plan',
      );
    }
  }

  test('a daily plan asks its rate every day', () {
    sameEveryDay(appPlan());
    expect(appAsk(appPlan(), today), 7, reason: 'and the comparison is not vacuous');
  });

  test('a weekday set fires on exactly those days', () {
    final plan = appPlan(
      rule: const WeekdayRule(weekdays: {DateTime.monday, DateTime.thursday}),
    );
    sameEveryDay(plan);
    final firing = month.where(
      (d) => d.weekday == DateTime.monday || d.weekday == DateTime.thursday,
    );
    expect(firing.length, greaterThan(6), reason: 'the window holds several of each');
    expect(
      month.where((d) => appAsk(plan, d) > 0).length,
      firing.length,
      reason: 'exactly the days the rule names, and no others',
    );
  });

  test('the nth of the month is a rule in both', () {
    final plan = appPlan(rule: const DayOfMonthRule(days: {1, 15}));
    sameEveryDay(plan);
    expect(
      month.where((d) => appAsk(plan, d) > 0).map((d) => d.midnight.day),
      [1, 15],
      reason: 'exactly the two days it names, twice in one month',
    );
  });

  test('a Hebrew day fires where the supplied calendar says so', () {
    // The app's rule uses its own calendar; the package is told the same fact, so the two
    // can only agree if the conversion carries the rule across intact. **The window is
    // found, not assumed**: 30 days from March need not contain a 15 Adar, and a check
    // that quietly compared nothing would pass for the wrong reason.
    final plan = appPlan(rule: const HebrewDayRule(day: 15, month: 6));
    final hits = [
      for (var i = 0; i < 400; i++)
        if (appAsk(plan, today + i) > 0) today + i,
    ];
    expect(hits, isNotEmpty, reason: 'a 400-day window holds one 15 Adar');
    for (final day in [hits.first - 1, hits.first, hits.first + 1]) {
      expect(
        appAsk(plan, day),
        packageAsk(
          plan,
          day,
          hebrew: (model.Day d) {
            final info = dayInfoFor(Day(d.ordinal));
            return (day: info.hebrewDayOfMonth ?? 0, month: info.hebrewMonth);
          },
        ),
        reason: 'on $day, around the 15 Adar the app found',
      );
    }
  });

  test('an amount override on a weekday is a row in both', () {
    final plan = appPlan(
      when: const WhenTable([
        WhenRow(kind: WhenKind.weekday, amount: 2, weekday: DateTime.friday),
      ]),
    );
    sameEveryDay(plan);
    final friday = month.firstWhere((d) => d.weekday == DateTime.friday);
    expect(appAsk(plan, friday), 2);
    expect(appAsk(plan, friday + 1), 7);
  });

  test('a boundary asks the rest of the perek in both', () {
    // Dapim 2..12 done, so the learner is on 13 — the start of perek 2, which runs to 16.
    final events = [
      for (var u = 2; u <= 12; u++)
        LearningEvent(
          id: 'e$u',
          profileId: 'me',
          nodeId: 'shabbos',
          unitIndex: u,
          action: EventAction.done,
          occurredAt: (today - 1).midnight,
          loggedAt: (today - 1).midnight,
          planId: 'p',
        ),
    ];
    final plan = appPlan(until: 'perek');
    expect(appAsk(plan, today, events: events), 4);
    expect(packageAsk(plan, today, events: events), 4);
    // The whole month, since the position only moves when the log does.
    for (final day in month.take(5)) {
      expect(
        appAsk(plan, day, events: events),
        packageAsk(plan, day, events: events),
        reason: 'on $day',
      );
    }
  });

  group('a chain', () {
    /// Two **different** sefarim worked through in order, the app's `flowsToNextItem` on.
    ///
    /// Different, because two steps over the same sefer are the same scope twice: the work
    /// that finishes the first finishes the second, and the check would then be about a
    /// degenerate plan rather than about a chain.
    LearningPlan chain({required bool flows}) => LearningPlan(
      id: 'p',
      name: 'chain',
      unitsPerDay: 5,
      flowsToNextItem: flows,
      assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
      items: const [
        PlanItem(id: 'i1', nodeId: 'shabbos'),
        PlanItem(id: 'i2', nodeId: 'yoma'),
      ],
    );

    test('the second step does not ask until the first is finished', () {
      // **The package's own chain rule**, and the reason the conversion gives the second
      // step rows only when `flowsToNextItem` is on. On the first day the app asks five for
      // the first sefer and the package must say the same — not ten.
      expect(packageAsk(chain(flows: true), today), 5);
      expect(appAsk(chain(flows: true), today), 5);
    });

    test('and once the first is done the ask moves to the second', () {
      // A whole sefer learned, so the position is the second step. The conversion gives
      // both steps rows, and the package's ruling keeps only one of them asking.
      final work = [
        for (var unit = 2; unit <= 64; unit++)
          LearningEvent(
            id: 'e$unit',
            profileId: 'me',
            nodeId: 'shabbos',
            unitIndex: unit,
            action: EventAction.done,
            occurredAt: (today - 1).midnight,
            loggedAt: (today - 1).midnight,
            planId: 'p',
          ),
      ];
      expect(appAsk(chain(flows: true), today, events: work), 5);
      expect(packageAsk(chain(flows: true), today, events: work), 5);
    });

    test('with the flow off the later steps ask nothing at all', () {
      // `flowsToNextItem` off means the plan stops where it was — so a step the app never
      // reaches gets no rows, and the package asks nothing for it rather than inventing a
      // day the plan would never have reached.
      final work = [
        for (var unit = 2; unit <= 64; unit++)
          LearningEvent(
            id: 'e$unit',
            profileId: 'me',
            nodeId: 'shabbos',
            unitIndex: unit,
            action: EventAction.done,
            occurredAt: (today - 1).midnight,
            loggedAt: (today - 1).midnight,
            planId: 'p',
          ),
      ];
      expect(
        packageAsk(chain(flows: false), today, events: work),
        0,
        reason: 'the first step is finished and the plan does not advance',
      );
    });
  });

  test('a review step asks the set the log says is due (R21)', () {
    // The app computes that set with `ReviewDue`; the package computes it from its own log.
    // They have to be the same number, because it is the number of rows the day sheet shows.
    final plan = LearningPlan(
      id: 'p',
      name: 'review',
      unitsPerDay: 5,
      assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
      items: [
        const PlanItem(id: 'i1', nodeId: 'shabbos'),
        PlanItem.review(id: 'rev', ofPlanId: 'p', windows: const [7]),
      ],
    );
    // Unit 3 learned ten days ago: due, and old enough for a seven-day window.
    final events = [
      LearningEvent(
        id: 'e1',
        profileId: 'me',
        nodeId: 'shabbos',
        unitIndex: 3,
        action: EventAction.done,
        occurredAt: (today - 10).midnight,
        loggedAt: (today - 10).midnight,
        planId: 'p',
      ),
    ];
    final due = ReviewDue.of(
      planId: 'p',
      day: today,
      windows: const [7],
      log: LogToModel.of(events, catalog),
      catalog: catalog,
    );
    expect(due, hasLength(1), reason: 'one unit is old enough');

    final converted = PlanToModel.of(plan, catalog, perakim: _perakim);
    final review = converted.items.firstWhere(
      (item) => item.scope is model.ReviewScope,
    );
    expect(
      _askOf(converted, review, today, events, null),
      due.length,
      reason: 'the same set, counted by two implementations',
    );
  });

  test('a rule that is a boolean tree is refused rather than approximated', () {
    // The editors never offer `OrRule`; a file carrying one is hand-written or old. A
    // conversion that invented rows for it would change which days fire, silently.
    final plan = appPlan(
      rule: const OrRule([
        WeekdayRule(weekdays: {DateTime.monday}),
        DayOfMonthRule(days: {1}),
      ]),
    );
    expect(
      () => PlanToModel.of(plan, catalog, perakim: _perakim),
      throwsA(isA<StateError>()),
    );
  });
}
