import 'dart:math' as math;

import 'ask.dart';
import 'day.dart';
import 'kind.dart';
import 'log.dart';
import 'plan.dart';

/// Where a plan stands — the numbers the plan screen shows.
///
/// **The numerator counts unit-days, not units** (`plan_rate.dart` already reasons this way): three
/// ticks of one daf on one day is one daf's work, and a rate that counted them three times would let
/// a duplicate tap make a plan look as though it were flying. Re-learning on a later day counts
/// again, because an endless plan's whole progress is re-learning.
///
/// **The denominator is the days the plan asked for something**, so a Shabbos-only plan kept up
/// perfectly is not reported as falling behind.
class Standing {
  const Standing({
    required this.doneUnits,
    required this.totalUnits,
    required this.activeDays,
    required this.unitDays,
    this.askedPerDay,
    this.ratePerDay,
    this.target,
    this.projectedFinish,
    this.requiredPerDay,
  });

  final int doneUnits;
  final int? totalUnits;
  final int activeDays;
  final int unitDays;
  final double? askedPerDay;
  final double? ratePerDay;
  final Day? target;
  final Day? projectedFinish;

  /// What it would take per asking day to hit [target] — the number the plan screen offers to adopt
  /// as a base row. Null when there is no target or no end to the scope.
  final double? requiredPerDay;

  /// A plan with no end reports a bare count and never a fraction (`#41`).
  double? get fraction =>
      totalUnits == null || totalUnits == 0 ? null : doneUnits / totalUnits!;

  bool? get onTrack {
    final t = target;
    final p = projectedFinish;
    if (t == null || p == null) return null;
    return p <= t;
  }

  @override
  String toString() => 'Standing(done $doneUnits/${totalUnits ?? "∞"}, '
      'active $activeDays, rate ${ratePerDay?.toStringAsFixed(2) ?? "-"})';
}

/// Computes a [Standing] for [plan] as of [asOf] (exclusive), over an optional window.
Standing standingFor({
  required Plan plan,
  required Log log,
  required SeferIndex sefers,
  required DayKinds kinds,
  required Day asOf,
  Day? since,
  CycleUnit? cycleUnit,
}) {
  final scope = plan.coveredUnits;
  final scopeSet = scope == null ? null : {...scope};

  // Numerator: distinct unit-days of work done for this plan.
  final unitDays = <(UnitRef, Day)>{};
  for (final m in log.forPlan(plan.id)) {
    if (!m.isLearning) continue;
    if (m.day >= asOf) continue;
    if (since != null && m.day < since) continue;
    final key = (m.seferId, m.unit);
    if (scopeSet != null && !scopeSet.contains(key)) continue;
    unitDays.add((key, m.day));
  }

  // Done units: distinct units currently learned for the plan.
  final done = <UnitRef>{};
  for (final ref in scopeSet ?? _refsFromMarks(plan, log)) {
    if (log.isDoneFor(plan.id, ref.$1, ref.$2)) done.add(ref);
  }

  final from = since ?? _firstDay(plan, log, asOf) ?? asOf;
  var activeDays = 0;
  var askedTotal = 0;
  final window = asOf - from;
  final cap = math.min(window, 3660);
  for (var i = 0; i < cap; i++) {
    final day = from.addDays(i);
    final asked = _askedOn(plan, day, kinds, log, sefers, cycleUnit);
    if (asked > 0) {
      activeDays++;
      askedTotal += asked;
    }
  }

  final rate = activeDays == 0 ? null : unitDays.length / activeDays;
  final askedPerDay = activeDays == 0 ? null : askedTotal / activeDays;
  final total = scope?.length;
  Day? projected;
  if (rate != null && rate > 0 && total != null) {
    final remaining = total - done.length;
    if (remaining > 0) {
      projected = asOf.addDays((remaining / rate).ceil());
    } else {
      projected = asOf;
    }
  }

  double? required;
  final target = _targetOf(plan);
  if (target != null && total != null && target > asOf) {
    var askingDays = 0;
    final span = target - asOf;
    for (var i = 0; i < span; i++) {
      final asked = _askedOn(plan, asOf.addDays(i), kinds, log, sefers, cycleUnit);
      if (asked > 0) askingDays++;
    }
    final remaining = total - done.length;
    if (askingDays > 0 && remaining > 0) required = remaining / askingDays;
  }

  return Standing(
    doneUnits: done.length,
    totalUnits: total,
    activeDays: activeDays,
    unitDays: unitDays.length,
    askedPerDay: askedPerDay,
    ratePerDay: rate,
    target: target,
    projectedFinish: projected,
    requiredPerDay: required,
  );
}

int _askedOn(
  Plan plan,
  Day day,
  DayKinds kinds,
  Log log,
  SeferIndex sefers,
  CycleUnit? cycleUnit,
) {
  var total = 0;
  for (final item in plan.items) {
    final ask = askFor(
      plan: plan,
      item: item,
      day: day,
      kinds: kinds,
      log: log,
      sefers: sefers,
      plans: PlanIndex([plan]),
      cycleUnit: cycleUnit,
      withSpillover: false,
    );
    if (ask is AskCount) total += ask.units;
  }
  return total;
}

Set<UnitRef> _refsFromMarks(Plan plan, Log log) => {
      for (final m in log.forPlan(plan.id))
        if (m.isLearning) (m.seferId, m.unit),
    };

Day? _firstDay(Plan plan, Log log, Day asOf) {
  Day? first;
  for (final m in log.forPlan(plan.id)) {
    if (m.day >= asOf) continue;
    if (first == null || m.day < first) first = m.day;
  }
  return first;
}

Day? _targetOf(Plan plan) {
  final own = plan.pacing;
  if (own is FinishBy) return own.day;
  Day? latest;
  for (final item in plan.items) {
    final p = item.pacing;
    if (p is FinishBy && (latest == null || p.day > latest)) latest = p.day;
  }
  return latest;
}
