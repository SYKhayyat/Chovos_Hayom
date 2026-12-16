import 'package:chovos_model/chovos_model.dart' as model;

import '../../core/day.dart';
import '../../core/planner_dates.dart';
import '../entities/catalog.dart';
import '../entities/catalog_node.dart';
import '../entities/layer.dart';
import '../entities/perek_map.dart';
import 'day_amount.dart';
import 'fold_log.dart';
import 'layer_roles.dart';
import 'learning_plan.dart';
import 'plan_position.dart';
import 'plan_to_model.dart';
import 'plan_run.dart';
import 'review_due.dart';

/// One unit a day's ledger offers, and what the log says about it.
///
/// **Three states, not two**, and the third is the one this type exists for. A
/// unit can be done on the day being looked at, done on a *different* day, or
/// not done. "Done elsewhere" is a separate claim: ticking it Thursday when you
/// actually did it Monday does not make Thursday look done, and the difference
/// is the user's business — a backlog is what the plan's pacing acts on next.
///
/// **[occurrence] is which pass of the unit this row is** (#50), and without it
/// a plan that asks for the same unit three times offers three identical rows
/// with the same key and the same state, so ticking one marks all three.
class LedgerUnit {
  const LedgerUnit({
    required this.nodeId,
    required this.unitIndex,
    required this.doneHere,
    required this.doneCount,
    required this.doneOn,
    this.doneToday = 0,
    this.occurrence = 0,
    this.recordedNotCounted = false,
    this.isReview = false,
  });

  /// The leaf the unit belongs to.
  final String nodeId;
  final int unitIndex;

  /// Which pass of this unit the row is: `0` for the first, `1` for the second,
  /// and so on. Always `0` unless the plan asked for more of this unit than the
  /// sefer holds.
  final int occurrence;

  /// Done **on the day this ledger is for** — and for pass [occurrence]
  /// specifically, so three passes show as three separate claims rather than one
  /// row that is true three times.
  final bool doneHere;

  /// How many times, ever. More than one is real: a unit learned seven years ago
  /// and again this month, or covered by two plans on the same day.
  final int doneCount;

  /// How many of those passes were **on this day**.
  ///
  /// Kept apart from [doneCount] because "already done elsewhere" has to mean
  /// satisfied *by another day's work*: a unit done twice today and once last week
  /// is owed its third pass today, and adding yesterday's pass into the count
  /// would quietly satisfy it.
  final int doneToday;

  /// The day it *was* done, when not done here. Null when never done.
  final Day? doneOn;

  /// Done, but not on this day. Shown rather than hidden.
  ///
  /// **Satisfied by *another day's* work, against [occurrence]** — the rule Daf
  /// Yomi has always relied on, generalised from "the unit" to "this pass of the
  /// unit". A unit learned last week is not owed again; a unit done twice today
  /// is still owed its third pass, and counting yesterday's pass into the
  /// comparison would quietly satisfy it.
  bool get doneElsewhere {
    if (doneHere || recordedNotCounted) return false;
    return doneCount - doneToday > occurrence;
  }

  /// **Recorded in the log, but not counted for the plan that is asking.**
  ///
  /// The third state, and the one `R2` creates: provenance is membership, so a
  /// unit ticked in the unit grid is *learned* and belongs to *no* plan. The day
  /// sheet must not call that "done" — the plan still owes it — and must not call
  /// it "not done" either, because the work is on the page and asking the user to
  /// do it twice is worse than either. So it says what happened, and offers the
  /// one tap that adopts it.
  ///
  /// Always false for a plan-less ledger, where the question cannot arise.
  final bool recordedNotCounted;

  /// **This row is a chazara, not a learn** (`R20`).
  ///
  /// It comes from a review step, so the tick that satisfies it writes a
  /// `reviewed` mark for the plan rather than a `done` one — a review is its own
  /// act, it restarts that plan's clock for the unit, and writing it as a learn
  /// would double the plan's learning count and leave the unit in tomorrow's due
  /// set. The row looks the same on screen and is a different statement in the
  /// log.
  final bool isReview;

  @override
  bool operator ==(Object other) =>
      other is LedgerUnit &&
      other.nodeId == nodeId &&
      other.unitIndex == unitIndex &&
      other.occurrence == occurrence &&
      other.doneHere == doneHere &&
      other.recordedNotCounted == recordedNotCounted &&
      other.doneCount == doneCount &&
      other.doneToday == doneToday &&
      other.doneOn == doneOn &&
      other.isReview == isReview;

  @override
  int get hashCode => Object.hash(
    nodeId,
    unitIndex,
    occurrence,
    doneHere,
    doneCount,
    doneToday,
    doneOn,
    recordedNotCounted,
    isReview,
  );

  @override
  String toString() =>
      'LedgerUnit($nodeId $unitIndex'
      '${occurrence == 0 ? '' : ' #$occurrence'}, '
      '${isReview ? 'review, ' : ''}'
      'here: $doneHere, count: $doneCount, on: $doneOn)';
}

/// The day's ledger: the units the plans asked for, with the log applied.
///
/// **The plan is the list; the log is what has been ticked against it.** A unit
/// ticked in the unit grid still appears here, because the plan still asks for
/// it, and the only way anything leaves is a deliberate planning act. A ledger
/// built from the log would shrink as the learner works, and the gap between
/// planned and done is the thing worth seeing.
class DayLedger {
  const DayLedger._();

  /// The units [day] owes for [plan], in range order.
  ///
  /// A plan asking for more units than its ranges hold is answered with what it
  /// has, **unless a range wraps** — and that is the whole of "do this N times a
  /// day" (#50).
  ///
  /// **A wrapping range cycles.** The wrap setting is the user saying "when you
  /// reach the end, go round again", so a plan asking for three over a range of
  /// one is asking for that unit three times, and the ledger hands out three
  /// rows for it. Before this it handed back **one** and the count line read
  /// "0 of 1 done" for a plan asking three — a number about the plan's size
  /// where the reader was asking about the plan's day.
  ///
  /// **A range that does not wrap still stops at its end**, short ledger and
  /// visible. It has nothing more to offer, and repeating its units would be
  /// inventing work the plan did not ask for; the two cases are exactly what
  /// tells them apart.
  ///
  /// **Over [PlanRange.rangesOf], not over `plan.items` directly.** A plan can
  /// name what to work through in its assignments rather than in a sequence, and
  /// a ledger that only walked the sequence offered such a plan no row at all —
  /// which reads on the day sheet as "nothing is scheduled here" about a plan
  /// that is plainly scheduled.
  static List<LedgerUnit> unitsFor(
    LearningPlan plan,
    Catalog catalog,
    LogFold fold,
    Day day, {
    required AskAmount ask,
    required model.Log modelLog,
    model.DayKinds kinds = const model.DayKinds([]),
    model.SeferIndex? sefers,
    PerekMap? Function(String nodeId)? perakim,
    LayerRoles? layers,
    DayTypesOf dayTypes = noDayTypes,
  }) {
    // **A plan whose scope the package cannot express keeps the app's own walk, and says so.**
    // A plan may name a *category* — "all of Shas" — or a sefer this build cannot see, and the
    // package's scope names one sefer; expanding a category into one item per leaf would change
    // what a step is. Everything else is `DayLedger.build`, so the position, the wrap, the
    // per-pass occurrences and the three states are computed once.
    if (!PlanToModel.hasScope(plan, catalog)) {
      return _unscoped(
        plan,
        catalog,
        fold,
        day,
        ask: ask,
        modelLog: modelLog,
        layers: layers,
        dayTypes: dayTypes,
      );
    }

    final converted = PlanToModel.of(plan, catalog, perakim: perakim);
    final built = model.DayLedger.build(
      plan: converted,
      day: PlanToModel.dayOf(day.midnight),
      kinds: kinds,
      log: modelLog,
      sefers: sefers ?? SeferIndexOf.of(catalog, perakim: perakim),
      plans: model.PlanIndex([converted]),
      requires: (seferId) =>
          layers?.requiredFor(seferId) ?? const {model.mainLayerId},
    );

    final reviewOf = <String, String>{
      for (final item in converted.items)
        if (item.scope case model.ReviewScope(:final ofPlanId)) item.id: ofPlanId,
    };
    final out = <LedgerUnit>[];
    void add(model.ItemLedger item) {
      final reviewed = reviewOf[item.itemId];
      for (final row in item.rows) {
        out.add(
          _fromRow(
            row,
            catalog: catalog,
            modelLog: modelLog,
            // A review row counts the marks of the plan it *reviews* (`R20`): the tick that
            // satisfies it is written for that plan, which is what restarts its clock.
            planId: reviewed ?? plan.id,
            isReview: reviewed != null,
          ),
        );
      }
    }

    // **The sefer work first, then the review steps**, which is the order the app has always
    // shown: a day reads "five dapim and a chazara", not "a chazara" wherever the step happens
    // to sit in the plan. The package keeps the plan's own order, so this is the one place the
    // two orders differ and the translation is where the app's order lives.
    for (final item in built.items) {
      if (!reviewOf.containsKey(item.itemId)) add(item);
    }
    for (final item in built.items) {
      if (reviewOf.containsKey(item.itemId)) add(item);
    }
    return out;
  }

  /// One package row as the app's ledger unit: the index back to a printed number, and the
  /// counts the row already carries.
  static LedgerUnit _fromRow(
    model.LedgerRow row, {
    required Catalog catalog,
    required model.Log modelLog,
    required String planId,
    required bool isReview,
  }) {
    final node = catalog.byId(row.seferId);
    // The package counts from 1 and the app prints the sefer's own numbers — the inverse of
    // `PlanToModel.unitIndexOf`, and the same shift `PlanToModel._scopeOf` writes.
    final printed = node == null || node.unitOffset <= 0
        ? row.unit
        : row.unit + node.unitOffset - 1;
    final last = modelLog.lastDoneDayFor(planId, row.seferId, row.unit);
    return LedgerUnit(
      nodeId: row.seferId,
      unitIndex: printed,
      occurrence: row.occurrence,
      isReview: isReview,
      doneHere: row.state == model.LedgerState.doneHere,
      doneCount: row.passes,
      doneToday: row.passesOnDay,
      doneOn: row.passes == 0 || last == null ? null : Day.of(last.date),
      recordedNotCounted: row.state == model.LedgerState.recordedNotCounted,
    );
  }

  /// The walk for a plan the package cannot scope — a category, or a sefer this build cannot
  /// see. Kept whole rather than bent into the package's shape: the rows are the same question
  /// over a range the package has no word for, and a plan on "all of Shas" is a real one (the
  /// calculator's goal).
  static List<LedgerUnit> _unscoped(
    LearningPlan plan,
    Catalog catalog,
    LogFold fold,
    Day day, {
    required AskAmount ask,
    required model.Log modelLog,
    LayerRoles? layers,
    DayTypesOf dayTypes = noDayTypes,
  }) {
    // **The plan's day, which is not always its rate** (`R25`): a plan asking for
    // the rest of the perek wants a number only the log can say — and that number
    // is [ask]'s, the same one every other reader of this plan's amount gets. It
    // used to be composed here, which is how a ledger and a calendar cell could
    // answer differently about one plan on one day.
    final amount = ask(plan, day);
    if (amount <= 0) return const [];

    final out = <LedgerUnit>[];
    final info = dayInfoFor(day);
    final types = dayTypes(day);
    // **Passes of each unit, not rows.** Two units on the same day are both
    // their first occurrence; only a unit coming round again is its second. The
    // row's own index would have made Daf Yomi's first three dapim read as three
    // passes of one unit.
    final seen = <(String, int), int>{};
    // **Where the plan has got to, so the day offers the work that is next.** A
    // plan walked from its range's start would show dapim 2–6 on day forty with all
    // of them already ticked, and the one question this list answers — "what do I
    // learn today" — with yesterday's answer. `R25`'s boundary makes it plain: the
    // ask is the rest of the perek from *here*, and rows from the start would be a
    // different perek.
    final position = PlanProgress.positionOn(plan, catalog, fold, day);
    final from = position.unitIndex;
    final current = position.itemIndex;
    final ranges = PlanRange.rangesOf(plan, catalog);
    for (var i = 0; i < ranges.length; i++) {
      if (out.length >= amount) break;
      final range = ranges[i];
      if (range == null) continue;
      for (final (node, unit) in _walk(range, catalog, range.wraps)) {
        if (out.length >= amount) break;
        if (from != null && i == current && unit < from) continue;
        final occurrence = seen.update(
          (node.id, unit),
          (n) => n + 1,
          ifAbsent: () => 0,
        );
        out.add(
          _unit(node.id, unit, fold, day, layers, occurrence, planId: plan.id),
        );
      }
    }
    // **The review steps come after the sefer work**, and they are not counted
    // against [amount]: a review is derived work over what the plan has already
    // covered (`R21`), not part of the plan's rate. Adding it to the rate would
    // make "five dapim and a chazara" ask for six dapim.
    for (final item in plan.items) {
      if (!item.isReview) continue;
      if (!ReviewDue.asksOn(item, plan, info, types)) continue;
      final due = ReviewDue.of(
        planId: item.reviewOf!,
        day: day,
        windows: item.windows,
        log: modelLog,
        catalog: catalog,
      );
      final planId = item.reviewOf!;
      final added = <(String, int)>{};
      for (final unit in due) {
        added.add((unit.nodeId, unit.unitIndex));
        out.add(
          _unit(
            unit.nodeId,
            unit.unitIndex,
            fold,
            day,
            layers,
            0,
            planId: planId,
            isReview: true,
          ),
        );
      }
      // **A review ticked today stays on the list.** The due set is what was
      // owed this morning, so today's own pass has already taken the unit out of
      // it — and a day's list that shrinks as you work is the one thing `R9`
      // forbids. The add-back is exactly "this plan ticked it today", never
      // "this unit changed today", so a fresh learn of something not due cannot
      // slip in: it would have to be in the due set already.
      fold.tickedByPlan(planId).forEach((nodeId, byUnit) {
        byUnit.forEach((unit, byDay) {
          if ((byDay[day] ?? 0) <= 0) return;
          if (!added.add((nodeId, unit))) return;
          out.add(
            _unit(
              nodeId,
              unit,
              fold,
              day,
              layers,
              0,
              planId: planId,
              isReview: true,
            ),
          );
        });
      });
    }
    return out;
  }

  /// Whether a review step asks on this day.
  ///
  /// A review step has no rate, so the plan's own amount cannot speak for it —
  /// but a *day off* still can: a step with rows asks only when its own rows say
  /// so, and a step with no rows asks whenever the plan asks anything at all.
  ///
  /// **The fallback is 0, not the plan's rate.** With rows, the table is the
  /// whole statement, so `when: dateAmount(Shabbos) = 0` rests the chazara while
  /// the sefer work carries on. Taking the plan's rate as the base would make a
  /// step that names one day a week ask on all seven.



  /// One range's units, **round again** when it [wraps] and the day's amount is
  /// not yet met.
  ///
  /// **Generated, never held.** `PlanRange.walk` is a generator, so a second
  /// round is a second walk rather than a copy of the first — which matters
  /// because a range can be a whole category and a day asks for three of it.
  ///
  /// **From the start, not from where it stopped.** That is what "go round
  /// again" means, and it keeps a day's sequence a predictable shape: a range of
  /// `a, b` asked for five is `a b a b a`. The occurrence is the row's own index
  /// in the day's ledger, so the two cannot drift apart.
  static Iterable<(CatalogNode, int)> _walk(
    PlanRange range,
    Catalog catalog,
    bool wraps,
  ) sync* {
    if (!wraps) {
      yield* range.walk(catalog);
      return;
    }
    for (var round = 0; round < _horizon; round++) {
      yield* range.walk(catalog);
    }
  }

  /// How many times a wrapping range may go round for one day.
  ///
  /// The day's own amount already bounds it — the caller stops at `amount` — so
  /// this is a backstop against a malformed amount rather than a policy.
  static const _horizon = 1000;

  /// The ledger for every plan that asks for something on [day], dropping the
  /// ones that owe nothing.
  ///
  /// A plan whose weekday or date override says `0` is a **deliberate day off**,
  /// so it contributes no ledger at all. That is the same "0 means nothing
  /// today, not not-configured" rule the calendar and the editor keep, and
  /// losing it here would make a day off look like an absence.
  static List<({LearningPlan plan, List<LedgerUnit> units})> forDay(
    List<LearningPlan> plans,
    Catalog catalog,
    LogFold fold,
    Day day, {
    required AskAmount ask,
    required model.Log modelLog,
    model.DayKinds kinds = const model.DayKinds([]),
    model.SeferIndex? sefers,
    PerekMap? Function(String nodeId)? perakim,
    LayerRoles? layers,
    DayTypesOf dayTypes = noDayTypes,
  }) => [
    for (final plan in plans)
      if (PlannerSchedule.assignmentsOn(plan, dayInfoFor(day)).isNotEmpty)
        () {
          final units = unitsFor(
            plan,
            catalog,
            fold,
            day,
            ask: ask,
            modelLog: modelLog,
            kinds: kinds,
            sefers: sefers,
            perakim: perakim,
            layers: layers,
            dayTypes: dayTypes,
          );
          return (plan: plan, units: units);
        }(),
  ].where((e) => e.units.isNotEmpty).toList();

  /// One unit's row, for pass [occurrence] of it on this day.
  ///
  /// **[occurrence] is what makes "three times a day" three claims rather than
  /// one**, and it needs no new stored state: the log already counts how many
  /// times a unit was done on a day (`LogFold.doneCountOn`), so the *k*th row of
  /// a unit is done when the day has counted more than *k* passes of it.
  static LedgerUnit _unit(
    String nodeId,
    int unit,
    LogFold fold,
    Day day,
    LayerRoles? layers,
    int occurrence, {
    String? planId,
    bool isReview = false,
  }) {
    final required = layers?.requiredFor(nodeId) ?? {mainLayerId};
    final learned = required.every(fold.completedLayers(nodeId, unit).contains);
    final at = fold.doneAt(nodeId, unit);
    // Whose mark the row is counting. With a plan id, only that plan's own marks
    // count (R2); without one the ledger is about the node, and every mark does.
    final forPlan = planId == null ? null : fold.doneAtFor(planId, nodeId, unit);
    // **Counted only while the unit still counts as learned.** A count is
    // history, and history is real even after an un-mark; but a unit the user has
    // un-ticked is not owed work, so the ledger must not offer it as either done
    // or still-outstanding. The raw count is kept for display.
    final passesToday = fold.doneCountOn(nodeId, unit, day);
    if (planId != null) {
      // **Plan-scoped, and still per pass.** The arithmetic is the same one the
      // plan-less branch uses — a plan that asks for a unit three times is owed
      // its second pass after the first is ticked — over this plan's own ticks
      // instead of everyone's. Swapping in a plain "does the plan have this unit"
      // would have made a repeat plan read as done after one tick.
      final passesForPlan = fold.passesFor(planId, nodeId, unit);
      final todayForPlan = fold.passesOnFor(planId, nodeId, unit, day);
      return LedgerUnit(
        nodeId: nodeId,
        unitIndex: unit,
        occurrence: occurrence,
        isReview: isReview,
        doneHere: learned && todayForPlan > occurrence,
        doneCount: learned ? passesForPlan : 0,
        doneToday: learned ? todayForPlan : 0,
        doneOn: forPlan == null ? null : Day.of(forPlan),
        // Learned, but not one tick of it this plan's. The row is offered, not
        // hidden: the user did the work, the plan cannot count it, and the one
        // tap beside the row makes it count.
        recordedNotCounted: learned && passesForPlan == 0,
      );
    }
    return LedgerUnit(
      nodeId: nodeId,
      unitIndex: unit,
      occurrence: occurrence,
      isReview: isReview,
      doneHere: learned && passesToday > occurrence,
      doneCount: learned ? fold.doneCount(nodeId, unit) : 0,
      doneToday: learned ? passesToday : 0,
      doneOn: learned && at != null ? Day.of(at) : null,
    );
  }

  /// How many of [units] were done on the day itself.
  static int doneOnDay(List<LedgerUnit> units) =>
      units.where((u) => u.doneHere).length;

  /// How many are still owed: never done.
  static int owed(List<LedgerUnit> units) =>
      units.where((u) => !u.doneHere && !u.doneElsewhere).length;
}
