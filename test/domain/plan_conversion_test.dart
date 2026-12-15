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
import 'package:chovos_hayom/domain/usecases/plan_ask.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:chovos_hayom/core/planner_dates.dart';
import 'package:flutter_test/flutter_test.dart';

import 'plan_conversion.dart';

/// **Is the conversion faithful?** (`comtai` #3, step 3)
///
/// `PlanConversion` says what a `LearningPlan` becomes as a `model.Plan`. This file asks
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

final catalog = Catalog(const [shabbosNode]);
const perekMap = PerekMap(node: shabbosNode, starts: [2, 13, 17, 26]);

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
  return PlanAsk.amountFor(
    plan: plan,
    day: day,
    info: info,
    catalog: catalog,
    fold: FoldLog.fold(events),
    perakim: (id) => id == 'shabbos' ? perekMap : null,
  );
}

/// What the package says, with `AskNone` read as zero.
int packageAsk(
  LearningPlan plan,
  Day day, {
  List<LearningEvent> events = const [],
  model.HebrewDate? hebrew,
}) {
  final converted = PlanConversion.of(plan, catalog);
  final ask = model.askFor(
    plan: converted,
    item: converted.items.single,
    day: toModelDay(day),
    kinds: const model.DayKinds([]),
    hebrewDate: hebrew,
    log: model.Log([
      for (final e in events)
        model.Mark(
          id: e.id,
          seq: _seq++,
          seferId: e.nodeId,
          // The app's printed unit is the package's index plus the offset.
          unit: e.unitIndex - 1,
          day: toModelDay(Day.of(e.occurredAt)),
          kind: e.action == EventAction.done
              ? model.MarkKind.done
              : model.MarkKind.undone,
          planId: e.planId,
        ),
    ]),
    sefers: model.SeferIndex([
      model.Sefer(
        id: 'shabbos',
        name: 'Shabbos',
        unitName: 'daf',
        unitCount: 63,
        groupingName: 'perek',
        grouping: model.UnitMap(const [1, 12, 16, 25]),
      ),
    ]),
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
      () => PlanConversion.of(plan, catalog),
      throwsA(isA<StateError>()),
    );
  });
}
