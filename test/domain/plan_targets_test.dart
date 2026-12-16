import 'package:chovos_model/chovos_model.dart' as model;

import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/layer_roles.dart';
import 'package:chovos_hayom/domain/usecases/plan_rate.dart';
import 'package:chovos_hayom/domain/usecases/plan_targets.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// **`R22` — the target is per plan, with a per-item override, and both are
/// checks.**
///
/// The thing this file exists to pin down is that the two targets answer about
/// two different spans and are therefore reported together, not chosen between:
/// Yoma can be on time for Chanuka while the chain of four sefarim misses Purim,
/// and a screen that showed one number would be lying about the other.
///
/// The second thing is the equal-and-opposite failure: a target with no rate
/// behind it is **not** "behind". A plan three days old has not missed anything
/// yet, and a warning on it teaches the user to ignore warnings.
var _seq = 0;

LearningEvent done(String node, int unit, Day day) => LearningEvent(
  id: 'e${_seq++}',
  profileId: 'p',
  nodeId: node,
  unitIndex: unit,
  action: EventAction.done,
  occurredAt: day.midnight,
  loggedAt: day.midnight,
  planId: 'p',
);

final today = Day.of(DateTime.utc(2026, 3, 10));

final catalog = Catalog([
  const CatalogNode(
    id: 'root',
    parentId: null,
    name: 'Root',
    kind: NodeKind.category,
  ),
  const CatalogNode(
    id: 'yoma',
    parentId: 'root',
    name: 'Yoma',
    kind: NodeKind.leaf,
    unitLabel: UnitLabel.daf,
    unitCount: 10,
    unitOffset: 2,
  ),
  const CatalogNode(
    id: 'sukkah',
    parentId: 'root',
    name: 'Sukkah',
    kind: NodeKind.leaf,
    unitLabel: UnitLabel.daf,
    unitCount: 10,
    unitOffset: 2,
  ),
]);

/// Two sefarim in a chain, the first of them carrying its own deadline.
LearningPlan plan({
  Day? yomaBy,
  Day? chainBy,
  bool flows = true,
  int unitsPerDay = 2,
  Day? start,
  bool noStart = false,
  SpilloverMode spillover = SpilloverMode.catchUp,
  WhenTable when = WhenTable.empty,
}) => LearningPlan(
  id: 'p',
  name: 'P',
  unitsPerDay: unitsPerDay,
  flowsToNextItem: flows,
  spillover: spillover,
  when: when,
  startDay: noStart ? null : (start ?? today - 30),
  pacing: chainBy == null ? AmountPerDay(unitsPerDay) : FinishBy(chainBy),
  items: [
    PlanItem(id: 'i0', nodeId: 'yoma', finishBy: yomaBy),
    PlanItem(id: 'i1', nodeId: 'sukkah'),
  ],
  assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
);

/// Yoma's ten units, all learnt by the day asked about.
List<LearningEvent> yomaThrough(int lastUnit, Day day) => [
  for (var u = 2; u <= lastUnit; u++) done('yoma', u, day),
];

/// The package's view of the same events the app's fold was built from.
model.Log logOf(List<LearningEvent> events) => LogToModel.of(events, catalog);

/// The three target questions, with the shape the tests already use.
///
/// The solvers read the **log** now rather than the fold, so each wrapper builds both from the one
/// event list a test already has: the fold still answers "who is in hand", the log answers the
/// numbers. One place, so the two can never be built from different events by accident.
TargetCheck? currentTarget(
  LearningPlan plan,
  Catalog catalog,
  List<LearningEvent> events,
  Day asOf, {
  LayerRoles? layers,
  model.DayKinds kinds = const model.DayKinds(),
  int recentDays = PlanRate.recentWindow,
}) => PlanTargets.current(
  plan,
  catalog,
  FoldLog.fold(events),
  asOf,
  log: logOf(events),
  layers: layers,
  kinds: kinds,
  recentDays: recentDays,
);

TargetCheck? itemTarget(
  LearningPlan plan,
  Catalog catalog,
  List<LearningEvent> events,
  Day asOf,
  int index, {
  LayerRoles? layers,
  model.DayKinds kinds = const model.DayKinds(),
}) => PlanTargets.forItem(
  plan,
  catalog,
  FoldLog.fold(events),
  asOf,
  index,
  log: logOf(events),
  layers: layers,
  kinds: kinds,
);

TargetCheck? chainTarget(
  LearningPlan plan,
  Catalog catalog,
  List<LearningEvent> events,
  Day asOf, {
  LayerRoles? layers,
  model.DayKinds kinds = const model.DayKinds(),
}) => PlanTargets.chain(
  plan,
  catalog,
  FoldLog.fold(events),
  asOf,
  log: logOf(events),
  layers: layers,
  kinds: kinds,
);

void main() {
  setUp(() => _seq = 0);

  group('the step in hand speaks for itself', () {
    test('a step with a date is checked while that step is current', () {
      final target = currentTarget(
        plan(yomaBy: today + 20, start: today - 5),
        catalog,
        yomaThrough(4, today - 4),
        today,
      )!;
      expect(target.what, 'yoma');
      expect(target.itemIndex, 0);
      expect(target.finishBy, today + 20);
      // Ten units, three done: seven left, over the 21 days the plan is open.
      expect(target.remaining, 7);
      expect(target.needsPerDay, 1, reason: '7 over 21 days, rounded up');
    });

    test('the step rate is the step\'s own, not the plan\'s', () {
      // Three units on Yoma over the week, while the plan asks for two a day. The
      // rate is counted over the days the step asked for something — seven of them
      // — so it is 3/7, not 3/3: a rate per day it *did* work would flatter a plan
      // that worked three days out of seven.
      final target = currentTarget(
        plan(yomaBy: today + 20, start: today - 5),
        catalog,
        [
          done('yoma', 2, today - 3),
          done('yoma', 3, today - 2),
          done('yoma', 4, today - 1),
        ],
        today,
      )!;
      expect(target.recentPerDay, closeTo(3 / 7, 1e-9));
      expect(target.recentDays, 7);
    });

    test('a step on pace is not behind, and the same step short of time is', () {
      // Seven units over the last seven days: one a day, which is what the plan
      // asks. Three units left and a week to do them in — on time.
      final marks = [
        for (var d = 1; d <= 7; d++) done('yoma', 1 + d, today - d),
      ];
      final onPace = currentTarget(
        plan(yomaBy: today + 6, start: today - 15),
        catalog,
        marks,
        today,
      )!;
      expect(onPace.remaining, 3);
      expect(onPace.needsPerDay, 1, reason: 'three over seven days');
      expect(onPace.recentPerDay, 1.0);
      expect(onPace.isBehind, isFalse);
      expect(onPace.isOnPace, isTrue);

      // The same work, one day to finish in: two a day needed, one being done.
      final behind = currentTarget(
        plan(yomaBy: today + 1, start: today - 15),
        catalog,
        marks,
        today,
      )!;
      expect(behind.needsPerDay, 2, reason: 'three over today and tomorrow');
      expect(behind.isBehind, isTrue);
      expect(behind.finish, isNotNull, reason: 'it projects, at its own rate');
      expect(
        behind.finish! > behind.finishBy,
        isTrue,
        reason: 'at one a day, three units land after tomorrow',
      );
    });

    test('a step that has not started warns about nothing', () {
      // No start day and no marks: there is no rate, so there is nothing to be
      // behind. A plan that *has* started and done nothing is behind, and the
      // next test says so.
      final target = currentTarget(
        plan(yomaBy: today + 3, noStart: true),
        catalog,
        const [],
        today,
      )!;
      expect(target.remaining, 10);
      expect(
        target.needsPerDay,
        isNotNull,
        reason: 'the arithmetic still runs',
      );
      expect(target.recentPerDay, isNull);
      expect(
        target.isBehind,
        isFalse,
        reason: 'no rate is not the same as a bad rate',
      );
    });

    test('a plan that started and did nothing is behind', () {
      final target = currentTarget(
        plan(yomaBy: today + 3, start: today - 5),
        catalog,
        const [],
        today,
      )!;
      expect(target.recentPerDay, 0.0);
      expect(
        target.isBehind,
        isTrue,
        reason: 'it began five days ago and nothing has been marked',
      );
    });

    test('the second step is checked once the first is behind us', () {
      // Yoma finished, so the position has moved on — and Sukkah has no date, so
      // there is nothing to check, which is the honest answer rather than the
      // previous step's target lingering.
      final target = currentTarget(
        plan(yomaBy: today + 20, start: today - 20),
        catalog,
        yomaThrough(11, today - 2),
        today,
      );
      expect(target, isNull);
    });

    test('a step with no date of its own asks nothing of this check', () {
      expect(
        currentTarget(
          plan(yomaBy: null, start: today - 5),
          catalog,
          const [],
          today,
        ),
        isNull,
      );
    });

    test('a finished step is complete rather than behind', () {
      final target = currentTarget(
        plan(yomaBy: today - 2, flows: false, start: today - 20),
        catalog,
        yomaThrough(11, today - 5),
        today,
      )!;
      expect(target.isComplete, isTrue);
      expect(target.isBehind, isFalse);
      expect(target.needsPerDay, isNull, reason: 'nothing left to schedule');
    });
  });

  group('the chain has its own target', () {
    test('a finish-by plan is checked against everything it covers', () {
      final target = chainTarget(
        plan(chainBy: today + 19, start: today - 5),
        catalog,
        yomaThrough(4, today - 4),
        today,
      )!;
      expect(target.what, isNull, reason: 'the chain, not one step');
      expect(target.itemIndex, isNull);
      expect(target.remaining, 17, reason: 'twenty units, three done');
      expect(target.needsPerDay, 1);
    });

    test('an amount-per-day plan has no date to be late for', () {
      expect(
        chainTarget(
          plan(chainBy: null, start: today - 5),
          catalog,
          const [],
          today,
        ),
        isNull,
        reason: 'it said how much, not by when',
      );
    });

    test('an endless chain has no finish to be on time for', () {
      final endless = LearningPlan(
        id: 'p',
        name: 'P',
        unitsPerDay: 2,
        pacing: FinishBy(today + 10),
        startDay: today - 5,
        items: const [PlanItem(id: 'i0', nodeId: 'yoma', wrapsRange: true)],
        assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
      );
      expect(
        chainTarget(endless, catalog, const [], today),
        isNull,
      );
    });

    test('both targets are reported at once, and may disagree', () {
      // The step is comfortably on time; the chain is not. This is the case `R22`
      // exists for, and the reason a screen shows two comparisons.
      final p = plan(yomaBy: today + 5, chainBy: today + 2, start: today - 15);
      final foldEvents = [
        for (var d = 1; d <= 7; d++) done('yoma', 1 + d, today - d),
      ];
      final fold = foldEvents;
      final step = currentTarget(p, catalog, fold, today)!;
      final chain = chainTarget(p, catalog, fold, today)!;
      expect(step.remaining, 3);
      expect(step.needsPerDay, 1, reason: 'three left over six days');
      expect(chain.remaining, 13, reason: 'twenty units, seven done');
      expect(chain.needsPerDay, 5, reason: 'thirteen left over three days');
      expect(step.isBehind, isFalse);
      expect(chain.isBehind, isTrue);
    });
  });

  group('a target survives the round trip', () {
    test('an item keeps its date, and one without says so', () {
      const item = PlanItem(id: 'i0', nodeId: 'yoma', finishBy: Day(20489));
      final back = PlanItem.fromJson(item.toJson());
      expect(back.finishBy, const Day(20489));
      expect(back, item);
      expect(
        PlanItem.fromJson(
          const PlanItem(id: 'i', nodeId: 'n').toJson(),
        ).finishBy,
        isNull,
      );
    });

    test('an item that differs only in when or by-when is a different item', () {
      // The comparison decides whether an edit is worth saving; two steps that
      // differ in their rows or their date must not compare equal.
      const a = PlanItem(id: 'i', nodeId: 'n', finishBy: Day(10));
      const b = PlanItem(id: 'i', nodeId: 'n', finishBy: Day(11));
      expect(a == b, isFalse);
      expect(a == a.withFinishBy(const Day(10)), isTrue);
      expect(a.withFinishBy(null).finishBy, isNull);
    });
  });

  group('where a slid plan ends (F10)', () {
    /// Four of Yoma's units marked, so the plan is six short of what it has
    /// asked for since it began five days ago — and it owes that whether or not
    /// anybody looks at the screen.
    final debtEvents = [
      done('yoma', 2, today - 3),
      done('yoma', 3, today - 2),
      done('yoma', 4, today - 1),
      done('yoma', 5, today - 1),
    ];
    final debt = debtEvents;

    test('a plan that owes work ends later than it promised', () {
      final chain = chainTarget(
        plan(
          chainBy: today + 10,
          start: today - 4,
          spillover: SpilloverMode.slide,
        ),
        catalog,
        debt,
        today,
      )!;
      expect(chain.finishBy, today + 10);
      expect(
        chain.slidTo,
        today + 13,
        reason: 'six owed at two a day is three more open days',
      );
      expect(chain.slidTo! > chain.finishBy, isTrue);
    });

    test('and the other two modes end where they promised', () {
      for (final mode in [SpilloverMode.catchUp, SpilloverMode.ignore]) {
        final chain = chainTarget(
          plan(chainBy: today + 10, start: today - 4, spillover: mode),
          catalog,
          debt,
          today,
        )!;
        expect(
          chain.slidTo,
          isNull,
          reason: '${mode.name} moves the work, not the end',
        );
      }
    });

    test('a plan that owes nothing has nothing to move', () {
      final chain = chainTarget(
        plan(
          chainBy: today + 10,
          start: today - 1,
          spillover: SpilloverMode.slide,
        ),
        catalog,
        // Four units against the four the plan asked for since it began
        // yesterday: nothing owed, so nothing to move.
        [
          done('yoma', 2, today - 1),
          done('yoma', 3, today - 1),
          done('yoma', 4, today),
          done('yoma', 5, today),
        ],
        today,
      )!;
      expect(chain.slidTo, isNull);
    });

    test('the debt is absorbed on open days, so a rest day costs a day', () {
      // Four owed at two a day is two days of make-up work. With Shabbos rested
      // those two days are Friday and Sunday, so the end moves to Sunday — a
      // calendar would have said Saturday, which is a day this plan never works.
      final chain = chainTarget(
        plan(
          chainBy: today + 2,
          start: today - 1,
          spillover: SpilloverMode.slide,
          when: WhenTable.ofParts(weekdays: {DateTime.saturday: 0}),
        ),
        catalog,
        const [],
        today,
      )!;
      expect(chain.slidTo, today + 5);
      expect(
        chain.slidTo!.weekday,
        isNot(DateTime.saturday),
        reason: 'the plan asks nothing on Shabbos, so it cannot end there',
      );
    });

    test('a step never moves the plan\'s own end', () {
      final step = currentTarget(
        plan(
          yomaBy: today + 20,
          start: today - 4,
          spillover: SpilloverMode.slide,
        ),
        catalog,
        debt,
        today,
      )!;
      expect(
        step.slidTo,
        isNull,
        reason: 'only the chain has an end for a slide to move',
      );
    });
  });
}
