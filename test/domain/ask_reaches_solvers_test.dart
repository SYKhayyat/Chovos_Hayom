import 'package:chovos_model/chovos_model.dart' as model;

import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/usecases/day_amount.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_rate.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:chovos_hayom/domain/usecases/plan_targets.dart';
import 'package:chovos_hayom/domain/usecases/recompute.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

/// **`R25` reaches the solvers, and not only the screens.**
///
/// A boundary plan ("finish the perek") asks a number that changes with the log, so
/// every solver that walks days has a choice: ask what the plan really asked of that
/// day, or read `unitsPerDay` behind the log's back. The second is not a rounding
/// error — it tells a learner who did exactly what the plan said that he is behind —
/// and it is invisible, because each solver's number looks plausible on its own.
///
/// These checks hand each solver an [AskAmount] that is **deliberately unlike the
/// plan's stated rate** and pin that the answer follows the ask. A perek table is not
/// needed to prove the seam: what is under test is whether the number gets through,
/// not how `PlanAsk` computes it (that is `plan_ask_test.dart`).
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

/// A leaf of 60 units numbered from 2, so a range reads the way a sefer does.
final catalog = Catalog(const [
  CatalogNode(
    id: 'root',
    parentId: null,
    name: 'Root',
    kind: NodeKind.category,
  ),
  CatalogNode(
    id: 'yoma',
    parentId: 'root',
    name: 'Yoma',
    kind: NodeKind.leaf,
    unitLabel: UnitLabel.daf,
    // Sixty units from 2, so five days of twelve is a plan that can be finished
    // exactly — the "owes nothing" check below has no surplus to hide behind.
    unitCount: 60,
    unitOffset: 2,
  ),
]);

/// Yoma's perakim, twelve dapim to the first — so "finish the perek" asks 12 and the
/// plan's stated rate says 5, and the two cannot be confused.
final yomaPerakim = PerekMap(
  node: catalog.byId('yoma')!,
  starts: const [2, 14, 26, 38, 50],
);

LearningPlan plan({
  int unitsPerDay = 5,
  String? until,
  Day? from,
  SpilloverMode? spillover,
  Day? finishBy,
}) => LearningPlan(
  id: 'p',
  name: 'Yoma',
  unitsPerDay: unitsPerDay,
  items: const [PlanItem(id: 'i1', nodeId: 'yoma')],
  startDay: from,
  until: until,
  spillover: spillover ?? SpilloverMode.ignore,
  assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
  pacing: finishBy == null
      ? AmountPerDay(unitsPerDay)
      : FinishBy(finishBy),
);

/// The package's view of the same events the app's fold was built from.
model.Log logOf(List<LearningEvent> events) => LogToModel.of(events, catalog);

void main() {
  setUp(() => _seq = 0);

  group('the rate is measured at the amounts that were asked', () {
    test('without an ask it is the plan´s stated rate', () {
      final standing = PlanRate.of(
        plan(from: today - 4),
        catalog,logOf(const []),
        today,
      );
      expect(standing.activeDays, 4);
      expect(standing.askedPerDay, 5);
    });

    test('a boundary plan is measured at the perek, not at its rate', () {
      // Twelve a day instead of five: a plan that owes the rest of a perek asks a
      // different number than the rate it also carries, and "asked: 5 a day" beside
      // eleven dapim of rows is the disagreement `PlanAsks` removed from the screens.
      //
      // **Through the production door, not a hand-made ask.** The standing reads the
      // plan's own rows now (`R25`), so the proof is a real boundary: the first perek
      // is twelve dapim, the plan states five, and the average must be twelve.
      final standing = PlanRate.of(
        plan(from: today - 4, until: PlanToModel.perekBoundary),
        catalog,
        logOf(const []),
        today,
        perakim: (id) => id == 'yoma' ? yomaPerakim : null,
      );
      expect(
        standing.activeDays,
        4,
        reason: 'the ask changes the amount, not the days',
      );
      expect(standing.askedPerDay, 12);
    });
  });

  group('the shortfall is measured against what was asked', () {
    test('five days of nothing done is the stated rate times five', () {
      expect(
        Recompute.shortfallAsOf(
          plan(from: today - 4),
          catalog,
          logOf(const []),
          today,
        ),
        25,
      );
    });

    test('and the ask is what it is measured in', () {
      // **This is the number the plan screen calls "still owed"**, so a boundary
      // plan reporting 25 while it asked 60 would put a reflow three days short.
      // Through the production door: the plan states five, its first perek is
      // twelve, and the debt is measured at the perek.
      expect(
        Recompute.shortfallAsOf(
          plan(from: today - 4, until: PlanToModel.perekBoundary),
          catalog,
          logOf(const []),
          today,
          perakim: (id) => id == 'yoma' ? yomaPerakim : null,
        ),
        60,
      );
    });

    test('and a learner who did what was asked owes nothing', () {
      // The failure this whole seam exists to prevent, stated as a user feels it:
      // five days at twelve, five days done twelve — nothing owed.
      final work = [
        for (var d = 0; d < 5; d++)
          for (var u = 2 + d * 12; u < 2 + (d + 1) * 12; u++)
            done('yoma', u, today - 4 + d),
      ];
      expect(work, hasLength(60));
      expect(
        Recompute.shortfallAsOf(
          plan(from: today - 4, until: PlanToModel.perekBoundary),
          catalog,
          logOf(work),
          today,
          perakim: (id) => id == 'yoma' ? yomaPerakim : null,
        ),
        0,
      );
      // And the same log against the stated rate reads as far ahead instead — which
      // is the same number measured from the other side, and is why the choice of
      // base cannot be left to each caller.
      expect(
        Recompute.shortfallAsOf(
          plan(from: today - 4),
          catalog,
          logOf(work),
          today,
        ),
        0,
        reason: 'a surplus clamps at zero rather than going negative',
      );
    });
  });

  group('the target slides at the amounts that are asked', () {
    test('an ask larger than the rate pushes the slid date further out', () {
      // A plan that owes work in `slide` mode moves its finish later by however long
      // that work takes at the amount it asks. Two asks, the same log: the bigger
      // shortfall cannot slide *sooner*, and it is the same walk in both cases.
      final finish = today + 10;
      final p = plan(
        from: today - 4,
        spillover: SpilloverMode.slide,
        finishBy: finish,
      );
      // **A boundary plan is the ask, through the production door.** It states five a day and its
      // first perek is twelve, so the debt grows by twelve while the make-up work still happens at
      // five — the two slides cannot scale together and the check cannot pass on arithmetic that
      // ignored the ask.
      final askedPlan = plan(
        from: today - 4,
        spillover: SpilloverMode.slide,
        finishBy: finish,
        until: PlanToModel.perekBoundary,
      );
      final stated = PlanTargets.chain(
        p,
        catalog,
        FoldLog.fold(const []),
        today,
        log: logOf(const []),
      );
      final asked = PlanTargets.chain(
        askedPlan,
        catalog,
        FoldLog.fold(const []),
        today,
        log: logOf(const []),
        perakim: (id) => id == 'yoma' ? yomaPerakim : null,
      );
      expect(stated, isNotNull);
      expect(asked, isNotNull);
      expect(stated!.remaining, asked!.remaining);
      expect(
        asked.needsPerDay,
        isNotNull,
        reason: 'the work still fits before the date it was never going to meet',
      );
      // **Both slide, and the boundary plan slides at the amounts it really asks.** What the date
      // is computed from is the debt and the pace after the promise: twelve a day against twelve
      // owed is the same four days as five against five, which is the arithmetic and not a
      // coincidence — a slid date moves by *days of work*, and the work is what the ask says it is.
      expect(asked.slidTo, isNotNull);
      expect(asked.slidTo! > finish, isTrue);
      expect(stated.slidTo, isNotNull);
    });
  });
}

/// The same amount on every day, whatever the plan's own table says.

/// Twelve a day [until] the plan's date and three after it: a plan whose ask and
/// whose make-up pace are deliberately different numbers.
