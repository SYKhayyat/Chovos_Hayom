import 'package:chovos_model/chovos_model.dart' as model;

import '../../core/day.dart';
import '../entities/catalog.dart';
import 'day_amount.dart';
import 'fold_log.dart';
import 'layer_roles.dart';
import 'learning_plan.dart';
import 'pacing_solver.dart';
import 'plan_position.dart';
import 'plan_rate.dart';
import 'plan_run.dart';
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
    LayerRoles? layers,
    DayTypesOf dayTypes = noDayTypes,
    int recentDays = PlanRate.recentWindow,
    AskAmount? ask,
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
      layers: layers,
      dayTypes: dayTypes,
      recentDays: recentDays,
      ask: ask,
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
    LayerRoles? layers,
    DayTypesOf dayTypes = noDayTypes,
    int recentDays = PlanRate.recentWindow,
    AskAmount? ask,
  }) {
    if (index < 0 || index >= plan.items.length) return null;
    final item = plan.items[index];
    final finishBy = item.finishBy;
    if (finishBy == null) return null;

    final range = PlanRange.resolve(plan, catalog, index);
    final total = range?.length ?? 0;
    final done = PlanRunProgress.doneInRange(
      plan,
      catalog,
      fold,
      asOf,
      index,
      layers: layers,
    );
    // **The plan's own ask, boundary included when the caller has the log** (`R25`),
    // and the step's rows still speak first (`R3`). Composed here rather than through
    // `DayAmount.forItem` because that one's fallback is the plan's *stated rate*:
    // handing it a boundary amount instead would re-apply the plan's own `add` rows a
    // second time. This is the same order `R3` gives, with one better base.
    int planDay(Day day) =>
        ask?.call(plan, day) ??
        DayAmount.of(plan, _info(day), dayTypes: dayTypes(day));
    // A review step asks nothing (`R21`); its amount is the set the log says is due.
    int asksOn(Day day) => item.isReview
        ? 0
        : item.when.rows.isEmpty
        ? planDay(day)
        : item.when.amountFor(day, dayTypes(day), fallback: planDay(day));
    // **The rate of this step, not of the plan.** A plan moving 30 a day across
    // four sefarim says nothing about whether *this* sefer lands by its date; the
    // step's own marks over the same window do, and they are read the same way
    // `PlanRate` reads the plan's.
    final from = asOf - recentDays;
    final activeDays = _activeDays(asOf, from, asksOn);
    // The window never reaches back past the plan's own start — work done before
    // a plan began is not this plan's progress, and the plan's start is a day, not
    // a nullable one, so the comparison is the guard.
    final start = plan.startDay;
    final since = start != null && from < start ? start : from;
    final before = PlanRunProgress.doneInRange(
      plan,
      catalog,
      fold,
      since,
      index,
      layers: layers,
    );
    // **A step that has not begun has no rate**, and reporting `0.0` for it would
    // make every fresh plan "behind" — wrong, and the fastest way to teach a user
    // to ignore the warning. "Begun" means the plan has a start day or the step
    // has progress: the same reading `PlanRate` makes for the plan as a whole, so
    // a step and its chain cannot disagree about whether work has started. A step
    // that *has* begun and then stopped is a different case, and there the zero is
    // real.
    final began = start != null || done > 0;
    final stepRate = activeDays == 0 || !began
        ? null
        : (done - before) / activeDays;
    return _target(
      asOf: asOf,
      asksOn: asksOn,
      what: item.label ?? item.nodeId,
      itemIndex: index,
      finishBy: finishBy,
      remaining: total - done,
      recentPerDay: stepRate,
      recentCount: activeDays,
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
    DayTypesOf dayTypes = noDayTypes,
    int recentDays = PlanRate.recentWindow,
    AskAmount? ask,
    model.DayKinds kinds = const model.DayKinds(),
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
    );
    final total = standing.total;
    if (total == null) return null; // endless: no finish to be on time for
    // **The plan's own table — [DayAmount.of], not the sum of its items.** A
    // chain of four sefarim at "ten a day" asks ten a day, not forty; and this is
    // the amount the day's ledger hands out and the amount `Recompute`'s owed
    // figure is counted in. Reading the items' sum here would divide one kind of
    // unit by another, and the two differ by a factor of two on a two-sefer chain.
    int asksOn(Day day) =>
        ask?.call(plan, day) ??
        DayAmount.of(plan, _info(day), dayTypes: dayTypes(day));
    // **The debt is the app's own answer, not a second subtraction.** This is the
    // same number the plan screen calls "still owed", and it is measured up to
    // *today inclusive* — the day you are looking at is the one whose work you
    // most want counted.
    final owed = Recompute.shortfallAsOf(
      plan,
      catalog,
      fold,
      asOf,
      dayTypes: dayTypes,
      ask: ask,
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

  /// How many days in `from..asOf` the target asks for anything — the
  /// denominator both rates and the required figure are counted over. Days that
  /// ask for nothing are not days you failed to work on.
  static int _activeDays(Day asOf, Day from, int Function(Day day) asksOn) {
    var days = 0;
    for (var day = from; day < asOf; day = day + 1) {
      if (asksOn(day) > 0) days++;
    }
    return days;
  }

  static DayInfo _info(Day day) =>
      DayInfo(day: day, weekday: day.weekday, dayOfMonth: day.midnight.day);
}
