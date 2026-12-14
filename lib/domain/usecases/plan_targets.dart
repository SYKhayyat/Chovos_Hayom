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
import 'recurrence.dart';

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
      other.itemIndex == itemIndex;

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
  }) {
    if (plan.items.isEmpty) return null;
    final position = PlanProgress.positionOn(
      plan,
      catalog,
      fold,
      asOf,
      layers: layers,
    );
    final index = position.itemIndex;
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
    int asksOn(Day day) =>
        DayAmount.forItem(item, plan, _info(day), dayTypes: dayTypes(day));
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
    LayerRoles? layers,
    DayTypesOf dayTypes = noDayTypes,
    int recentDays = PlanRate.recentWindow,
  }) {
    final finishBy = plan.pacing.finishDay;
    if (finishBy == null) return null;
    final standing = PlanRate.of(
      plan,
      catalog,
      fold,
      asOf,
      layers: layers,
      dayTypes: dayTypes,
      recentDays: recentDays,
    );
    final total = standing.total;
    if (total == null) return null; // endless: no finish to be on time for
    return _target(
      asOf: asOf,
      asksOn: (day) =>
          DayAmount.forPlan(plan, _info(day), dayTypes: dayTypes(day)),
      what: null,
      itemIndex: null,
      finishBy: finishBy,
      remaining: total - standing.done,
      recentPerDay: standing.recentPerDay,
      recentCount: standing.recentDays,
    );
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
