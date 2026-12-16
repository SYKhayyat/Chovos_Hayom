import 'package:chovos_model/chovos_model.dart' as model;

import '../../core/day.dart';
import '../entities/catalog.dart';
import '../entities/layer.dart';
import '../entities/perek_map.dart';
import 'day_amount.dart';
import 'fold_log.dart';
import 'layer_roles.dart';
import 'learning_plan.dart';
import 'pacing_solver.dart';
import 'plan_position.dart';
import 'plan_run.dart';
import 'plan_rate.dart';
import 'plan_to_model.dart';
import 'recompute.dart';
import 'recurrence.dart';
import 'spillover.dart';

/// **`R22`: the target is per plan, with a per-item override — and it is a check.**
///
/// Two targets can be in force at once, and they are not competitors because they
/// answer about different spans:
///
/// * the **plan's** target ("these four sefarim by Purim") is about the chain as a
///   whole, so it is checked against everything the plan covers;
/// * an **item's** target ("Yoma by Chanuka, then Sukkah by Purim") is about one
///   step, and while that step is the one being worked on, it is the target that
///   is checked.
///
/// Both are *checks* (`R8`). Neither distributes work, neither is stored, and
/// nothing here writes a row: the amounts come from the plan's own `when` table
/// and the dates come from the user. What this answers is the only question a
/// target can answer — **at the rate this plan is actually moving, does it land in
/// time?** — and it answers it by comparing two numbers that already exist, the
/// required rate and the recent one.
///
/// **Why the recent rate and not the average.** A plan that started well and
/// stopped is behind, and an average of the whole run would average the good
/// start into the answer. This is the same choice `PlanRate` made, for the same
/// reason.
class TargetCheck {
  const TargetCheck({
    required this.finishBy,
    required this.remaining,
    required this.needsPerDay,
    required this.recentPerDay,
    required this.recentDays,
    required this.finish,
    required this.what,
    this.itemIndex,
    this.slidTo,
  });

  /// The date the user named.
  final Day finishBy;

  /// Units still owed **for this target** — the step's own remainder when this is
  /// an item's target, the plan's remainder when it is the plan's.
  final int remaining;

  /// The rate that would land it exactly on [finishBy], counted over the days the
  /// plan actually asks for something. Null when those days cannot hold the work
  /// at all (see [PacingSolver.forFinish]).
  final int? needsPerDay;

  /// What has actually been going in over the recent window, per active day.
  /// Null when there is no window yet — a plan set up today has no rate, and
  /// "zero" would read as "stopped", which is a different and harsher statement.
  ///
  /// A fraction rather than a whole number, because 3.4 a day really is slower
  /// than 4 and rounding it to 3 would overstate how far behind the plan is.
  final double? recentPerDay;

  /// How many days the recent rate is averaged over, so a screen can name it.
  final int recentDays;

  /// Where the plan lands at the recent rate. Null when the recent rate is not
  /// known, or when it is not moving at all (`R24`: asks nothing).
  final Day? finish;

  /// What the target is about, for a screen to name: the item's label or node id,
  /// or null for the plan's own target.
  final String? what;

  /// Index of the item this target belongs to, or null for the plan's target.
  final int? itemIndex;

  /// Where a **slid** plan ends once what it owes is absorbed, or null.
  ///
  /// `slide` and `ignore` ask for the same amount on any given day; what separates
  /// them is where the plan ends (`F10`). Only the chain can answer it — a step
  /// does not slide the plan's own end — so this is null on a step's target, on
  /// the other two modes, and when nothing is owed.
  final Day? slidTo;

  /// True when the step or plan is done, so the target has nothing left to say
  /// beyond "made it".
  bool get isComplete => remaining <= 0;

  /// True when the plan will miss [finishBy] at the rate it is going.
  ///
  /// **False when the recent rate is unknown**, rather than true by default: a
  /// plan three days old has not missed anything yet, and a warning on it would
  /// teach the user to ignore the warning. The missing-rate case is a different
  /// statement and the screen can make it — [needsPerDay] is still there.
  bool get isBehind =>
      !isComplete &&
      needsPerDay != null &&
      recentPerDay != null &&
      recentPerDay! < needsPerDay!;

  /// True when the recent rate is enough, so the target is being met.
  bool get isOnPace =>
      !isComplete &&
      recentPerDay != null &&
      recentPerDay! >= (needsPerDay ?? 0);

  @override
  bool operator ==(Object other) =>
      other is TargetCheck &&
      other.finishBy == finishBy &&
      other.remaining == remaining &&
      other.needsPerDay == needsPerDay &&
      other.recentPerDay == recentPerDay &&
      other.recentDays == recentDays &&
      other.finish == finish &&
      other.what == what &&
      other.itemIndex == itemIndex &&
      other.slidTo == slidTo;

  @override
  int get hashCode => Object.hash(
    finishBy,
    remaining,
    needsPerDay,
    recentPerDay,
    recentDays,
    finish,
    what,
    itemIndex,
    slidTo,
  );

  @override
  String toString() =>
      'TargetCheck(${what ?? 'plan'} by $finishBy: needs $needsPerDay a day, '
      'doing ${recentPerDay ?? 'unknown'}, $remaining left)';
}

class PlanTargets {
  const PlanTargets._();

  /// The target in force for the step [plan] is currently on, or null when that
  /// step has none.
  ///
  /// **The step's target replaces the plan's while the step is current** — that is
  /// what "Yoma by Chanuka, then Sukkah by Purim" means. It does not remove the
  /// plan's: the chain is still one thing with one deadline, and a screen reports
  /// both ([current] for the step, [chain] for the plan) so a user can see that
  /// Yoma is on time while the chain is not. Reporting one would hide the answer
  /// to a question the other was asked.
  static TargetCheck? current(
    LearningPlan plan,
    Catalog catalog,
    LogFold fold,
    Day asOf, {
    required model.Log log,
    LayerRoles? layers,
    model.DayKinds kinds = const model.DayKinds(),
    int recentDays = PlanRate.recentWindow,
    PerekMap? Function(String nodeId)? perakim,
  }) {
    if (plan.items.isEmpty) return null;
    final position = PlanProgress.positionOn(
      plan,
      catalog,
      fold,
      asOf,
      layers: layers,
    );
    return forItem(
      plan,
      catalog,
      fold,
      asOf,
      position.itemIndex,
      log: log,
      layers: layers,
      kinds: kinds,
      recentDays: recentDays,
      perakim: perakim,
    );
  }

  /// The target on one **named step**, whoever is currently working it.
  ///
  /// [current] answers "the step in hand" because that is what a plan screen shows;
  /// a sefer's own grid asks a different question — *this sefer's* date — and the
  /// step it names is whichever of the plan's steps covers it. Both go through this
  /// one body so the two readings cannot drift into two kinds of arithmetic.
  static TargetCheck? forItem(
    LearningPlan plan,
    Catalog catalog,
    LogFold fold,
    Day asOf,
    int index, {
    required model.Log log,
    LayerRoles? layers,
    model.DayKinds kinds = const model.DayKinds(),
    int recentDays = PlanRate.recentWindow,
    PerekMap? Function(String nodeId)? perakim,
  }) {
    if (index < 0 || index >= plan.items.length) return null;
    final item = plan.items[index];
    final finishBy = item.finishBy;
    if (finishBy == null) return null;

    final converted = PlanToModel.of(plan, catalog, perakim: perakim);
    final sefers = SeferIndexOf.of(catalog, perakim: perakim);
    final modelItem = converted.itemById(item.id) ?? converted.items[index];
    // **The step's own ask, on the step's own days** (`R3`, `R25`): the step's rows speak first and
    // the plan's amount is the fallback, which is exactly what `askFor` answers for one item.
    int asksOn(Day day) => model.askedForItem(
      plan: converted,
      item: modelItem,
      day: model.Day(day.ordinal),
      kinds: kinds,
      log: log,
      sefers: sefers,
    );
    // **Answered by the model package**: the step's scope, its own marks and its rate over the
    // days it asks for something on. A plan moving thirty a day says nothing about whether *this*
    // sefer lands by its date.
    final standing = model.itemStandingFor(
      plan: converted,
      itemId: modelItem.id,
      log: log,
      sefers: sefers,
      kinds: kinds,
      asOf: model.Day(asOf.ordinal),
      recentDays: recentDays,
      requires: (seferId) => layers?.requiredFor(seferId) ?? const {mainLayerId},
    );
    // **A review step has no rate, and that is the app's rule, not a missing number** (`R21`): its
    // amount is the set the log says is due, so "how fast is it moving" is not a question about a
    // pace but about the work it is reviewing. The package would happily count review days; the
    // target on a review step reports the date and nothing else.
    final isReview = item.isReview;
    // **A scope the package cannot express keeps the app's arithmetic, and says so.** A plan may
    // name a *category* — the calculator's "all of Shas" goal — and the package's scope names one
    // sefer; expanding a category into one item per leaf would change what a step is. So for that
    // one shape the counts come from the app's own range arithmetic, which is the same number the
    // calculator showed, and the asking days come from the plan's stated table. Every other shape
    // is the package's.
    if (standing.totalUnits == 0 && PlanRange.resolve(plan, catalog, index) != null) {
      final total = PlanRange.resolve(plan, catalog, index)!.length;
      final done = PlanRunProgress.doneInRange(
        plan,
        catalog,
        fold,
        asOf,
        index,
        layers: layers,
      );
      // The stated table, with the kinds of day the caller supplied: the same reading
      // `PlanAsks` falls back to for a plan the package cannot scope.
      int planDay(Day day) => DayAmount.of(
        plan,
        DayInfo(day: day, weekday: day.weekday, dayOfMonth: day.midnight.day),
        dayTypes: kinds.of(model.Day(day.ordinal)),
      );
      return _target(
        asOf: asOf,
        asksOn: planDay,
        what: item.label ?? item.nodeId,
        itemIndex: index,
        finishBy: finishBy,
        remaining: total - done,
        recentPerDay: null,
        recentCount: 0,
      );
    }
    return _target(
      asOf: asOf,
      asksOn: isReview ? (_) => 0 : asksOn,
      what: item.label ?? item.nodeId,
      itemIndex: index,
      finishBy: finishBy,
      remaining: standing.remainingUnits,
      recentPerDay: isReview ? null : standing.recentPerDay,
      recentCount: isReview ? 0 : standing.recentDays,
    );
  }

  /// The plan's own target, from its pacing, or null when it has none.
  ///
  /// **`AmountPerDay` is not a target.** A plan that says "ten a day" has said how
  /// much, not by when; asking whether it meets a date it never named would
  /// invent the date. `FinishBy` is the target, and the plan screen shows the
  /// projection for it (which is where the editor's readout and this agree).
  static TargetCheck? chain(
    LearningPlan plan,
    Catalog catalog,
    LogFold fold,
    Day asOf, {
    required model.Log log,
    LayerRoles? layers,
    int recentDays = PlanRate.recentWindow,
    model.DayKinds kinds = const model.DayKinds(),
    PerekMap? Function(String nodeId)? perakim,
  }) {
    final finishBy = plan.pacing.finishDay;
    if (finishBy == null) return null;
    final standing = PlanRate.of(
      plan,
      catalog,
      log,
      asOf,
      layers: layers,
      kinds: kinds,
      recentDays: recentDays,
      perakim: perakim,
    );
    final total = standing.total;
    if (total == null) return null; // endless: no finish to be on time for
    // **The plan's own table — [DayAmount.of], not the sum of its items.** A
    // chain of four sefarim at "ten a day" asks ten a day, not forty; and this is
    // the amount the day's ledger hands out and the amount `Recompute`'s owed
    // figure is counted in. Reading the items' sum here would divide one kind of
    // unit by another, and the two differ by a factor of two on a two-sefer chain.
    final converted = PlanToModel.of(plan, catalog, perakim: perakim);
    final sefers = SeferIndexOf.of(catalog, perakim: perakim);
    // **The chain's ask is the sum over its steps** — `askedOn`, the same sum the day sheet hands
    // out, so a target and a ledger cannot disagree about a day the plan rests.
    int asksOn(Day day) => model.askedOn(
      plan: converted,
      day: model.Day(day.ordinal),
      kinds: kinds,
      log: log,
      sefers: sefers,
    );
    // **The debt is the app's own answer, not a second subtraction.** This is the
    // same number the plan screen calls "still owed", and it is measured up to
    // *today inclusive* — the day you are looking at is the one whose work you
    // most want counted.
    final owed = Recompute.shortfallAsOf(
      plan,
      catalog,
      log,
      asOf,
      kinds: kinds,
    );
    return _target(
      asOf: asOf,
      asksOn: asksOn,
      what: null,
      itemIndex: null,
      finishBy: finishBy,
      remaining: total - standing.done,
      recentPerDay: standing.recentPerDay,
      recentCount: standing.recentDays,
      slidTo: _slidTo(
        plan: plan,
        finishBy: finishBy,
        owed: owed,
        asksOn: asksOn,
      ),
    );
  }

  /// Where a **slid** plan ends once the work it owes is absorbed, or null when
  /// there is nothing to say.
  ///
  /// This is `F10`'s display half: `slide` was `catchUp` with a different name on
  /// every screen because its one distinguishing promise — the end moves — had
  /// nowhere to be computed. `PlanSchedule.slidFinish` computes it; this decides
  /// whether the screen has anything to show.
  static Day? _slidTo({
    required LearningPlan plan,
    required Day finishBy,
    required int owed,
    required int Function(Day) asksOn,
  }) {
    if (plan.spillover != SpilloverMode.slide || owed <= 0) return null;
    // **Absorbed at the plan's own ordinary ask, not at an average.** `slide`
    // promises the daily amount does not change, so the make-up work happens at
    // that same amount on the days the plan is open. Read from the day after the
    // finish forward, because the deficit lands *after* the plan's own end — and
    // looked a week ahead rather than at one day, because the first day past a
    // finish date is often a rest day, and a rest day absorbs nothing.
    var perDay = 0;
    for (var i = 1; i <= 7 && perDay == 0; i++) {
      perDay = asksOn(finishBy + i);
    }
    final moved = PlanSchedule.slidFinish(
      mode: plan.spillover,
      finish: finishBy,
      owed: owed,
      perDay: perDay,
      asksOn: asksOn,
    );
    // A date equal to the promise is not news, and a null is "no rate to slide
    // with" — both are the same statement on a screen: nothing has moved.
    return moved == null || moved == finishBy ? null : moved;
  }

  /// The shared arithmetic: required rate from the remaining units and the days
  /// the plan really has, projection from the rate it is really going at.
  ///
  /// One implementation for both targets, because the two differ only in *what*
  /// is being counted — the step or the chain — and a second copy of this
  /// arithmetic is how "the step says on time and the chain says behind" would
  /// become a bug instead of a fact.
  static TargetCheck _target({
    required Day asOf,
    required int Function(Day day) asksOn,
    required String? what,
    required int? itemIndex,
    required Day finishBy,
    required int remaining,
    required double? recentPerDay,
    required int recentCount,
    Day? slidTo,
  }) {
    final fit = remaining <= 0
        ? null
        : PacingSolver.forFinish(
            remaining: remaining,
            from: asOf,
            finish: finishBy,
            asksOn: asksOn,
          );
    // Where it lands at the rate it is actually going, from today rather than
    // from the plan's start: the past is spent, and a projection that re-walked
    // it would report a finish date the plan has already missed. Rounded down to
    // a whole unit because a projection can only walk whole units, and floored at
    // one so a fractional rate still moves instead of looping in place.
    final whole = recentPerDay?.floor();
    final finish = whole == null || whole <= 0 || remaining <= 0
        ? null
        : PacingSolver.finishFor(
            remaining: remaining,
            from: asOf,
            perDay: whole,
            asksOn: asksOn,
          )?.finish;
    return TargetCheck(
      finishBy: finishBy,
      remaining: remaining,
      needsPerDay: fit?.perDay,
      recentPerDay: recentPerDay,
      recentDays: recentCount,
      finish: finish,
      what: what,
      itemIndex: itemIndex,
      slidTo: slidTo,
    );
  }
}
