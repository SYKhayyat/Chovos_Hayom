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
    this.recentPerDay,
    this.recentDays = 0,
    this.since,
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

  /// The same rate over the last [recentDays] days, and **not instead of [ratePerDay]**.
  ///
  /// A whole-window average hides a plan that started well and stopped; a seven-day window is noisy
  /// on a plan three days old. Reporting one of them picks a side of that trade, so both are here
  /// and the caller shows each with the span it covers. Null unless `standingFor` was given a window
  /// — an unasked question is not the answer zero.
  final double? recentPerDay;

  /// The first day the window runs from — the plan's own start day, or the first day it was worked
  /// on when it never said one. Null when nothing has begun, which is the same state as a window
  /// with no days in it and is reported rather than replaced by "today".
  final Day? since;

  /// How many days [recentPerDay] actually spans. **Its own denominator, not the window size**: a
  /// young plan has a seven-day window three days wide, and dividing by seven would read as falling
  /// behind for the crime of being new. The span counts only days the plan asked for something on,
  /// for the reason [activeDays] does.
  final int recentDays;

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
  String toString() =>
      'Standing(done $doneUnits/${totalUnits ?? "∞"}, '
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
  int? recentDays,
  CycleUnit? cycleUnit,
  Set<String> Function(String seferId)? requires,
}) {
  final scope = _covered(plan, sefers);
  final scopeSet = scope == null ? null : {...scope};

  // Numerator: distinct unit-days of work done for this plan.
  //
  // **The last word on a unit that day is what counts, not the presence of a tick** — the same rule
  // `F11` fixed for the catch-up shortfall, in the other number that could forgive work the user took
  // back. Ticking five and un-ticking four must not read as a five-a-day pace: the rate feeds the
  // projection, so a forgiving numerator makes the plan finish sooner on paper than it will.
  final lastWord = <(UnitRef, Day), MarkKind>{};
  for (final m in log.forPlan(plan.id)) {
    if (m.day >= asOf) continue;
    final key = (m.seferId, m.unit);
    if (scopeSet != null && !scopeSet.contains(key)) continue;
    // Marks are sorted by `seq`, so the last write for a pair is the last word on that day.
    lastWord[(key, m.day)] = m.kind;
  }
  // **A unit that is not learned by the day asked about has no days to its name.** Ticking five
  // and later un-ticking one is a correction, not five days of work with a debt on one of them:
  // the number on the screen has to agree with the count beside it (`doneUnits`), or a plan shows
  // "4 done" and a rate measured on 5.
  final learnedAsOf = <UnitRef>{
    for (final ref in scopeSet ?? _refsFromMarks(plan, log))
      if (_learnedAsOf(log, plan.id, ref, asOf, requires)) ref,
  };

  int unitDaysSince(Day? from) => {
    for (final e in lastWord.entries)
      if (e.value != MarkKind.undone &&
          learnedAsOf.contains(e.key.$1) &&
          (from == null || e.key.$2 >= from))
        e.key,
  }.length;

  final unitDays = unitDaysSince(since);

  // Done units: distinct units currently learned for the plan.
  //
  // **What counts as learned is supplied, not assumed** — the same rule `askFor` follows for a
  // calendar it is not allowed to know (`R15`). Left out, this is the log's own reading ("some
  // layer of the unit is learned"), which is a fact about the data. Given a sefer's required
  // layers — the app's configured mefarshim, or the main layer by default — a daf with only a
  // mefaresh ticked is not a daf learned, and a rate that counted it would report a plan as
  // further along than the page behind it.
  final done = <UnitRef>{
    for (final ref in scopeSet ?? _refsFromMarks(plan, log))
      if (_learnedAsOf(log, plan.id, ref, asOf, requires)) ref,
  };

  // **A denominator with a beginning, and a ceiling on it.** `since` is the caller's window; the
  // plan's own start day is next, and only a plan that never said one is measured from its first
  // mark. A start day after the day asked about is not a slow plan — nothing has begun — so the
  // window is empty and every rate is null rather than zero.
  final stated = since ?? plan.startsOn;
  final from = stated ?? _firstDay(plan, log, asOf) ?? asOf;
  final notBegun = stated != null && stated >= asOf;
  var activeDays = 0;
  var askedTotal = 0;
  final window = asOf.daysBetween(from);
  final cap = notBegun ? 0 : math.min(window, 3660);
  for (var i = 0; i < cap; i++) {
    final day = from.addDays(i);
    final asked = _askedOn(plan, day, kinds, log, sefers, cycleUnit);
    if (asked > 0) {
      activeDays++;
      askedTotal += asked;
    }
  }

  final rate = activeDays == 0 ? null : unitDays / activeDays;

  // The recent window, if one was asked for. Two denominators, both counted the same way: days the
  // plan asked for something on, so a Shabbos-only plan is not read as a seventh of itself.
  double? recent;
  var recentSpan = 0;
  if (recentDays != null) {
    final window0 = asOf.addDays(-recentDays);
    final from0 = window0 < from ? from : window0;
    if (!notBegun && from0 < asOf) {
      var asking = 0;
      final span = asOf.daysBetween(from0);
      for (var i = 0; i < math.min(span, 3660); i++) {
        if (_askedOn(plan, from0.addDays(i), kinds, log, sefers, cycleUnit) > 0) {
          asking++;
        }
      }
      recentSpan = asking;
      if (asking > 0) recent = unitDaysSince(from0) / asking;
    }
  }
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
    final span = target.daysBetween(asOf);
    for (var i = 0; i < span; i++) {
      final asked = _askedOn(
        plan,
        asOf.addDays(i),
        kinds,
        log,
        sefers,
        cycleUnit,
      );
      if (asked > 0) askingDays++;
    }
    final remaining = total - done.length;
    if (askingDays > 0 && remaining > 0) required = remaining / askingDays;
  }

  return Standing(
    doneUnits: done.length,
    totalUnits: total,
    activeDays: activeDays,
    unitDays: unitDays,
    askedPerDay: askedPerDay,
    ratePerDay: rate,
    target: target,
    projectedFinish: projected,
    requiredPerDay: required,
    recentPerDay: recent,
    recentDays: recentSpan,
    since: activeDays == 0 ? null : from,
  );
}

/// Work the plan is **owed** as of [asOf], that day included.
///
/// Everything it asked for on the days it has run, less everything learned by the end of that day,
/// floored at zero — "still owed", the number the plan screen shows and the reflow sheet spreads.
///
/// **Not [shortfallBefore]**, which is the same word for a different question: that one is the
/// catch-up add handed to a *single day's* ask, bounded to the last [spilloverWindow] days on
/// purpose, because a shortfall is a nudge. This one is the whole debt since the plan began, and a
/// plan that has been running for a year owes a year's work. Reading one as the other gives a debt
/// that resets itself every month.
///
/// [asOf] is **included**, unlike [standingFor]: the day you are looking at is the day whose work
/// you most want counted, and a debt is a fact about right now.
int owedBy({
  required Plan plan,
  required Log log,
  required SeferIndex sefers,
  required DayKinds kinds,
  required Day asOf,
  Day? from,
  CycleUnit? cycleUnit,
  Set<String> Function(String seferId)? requires,
}) {
  final start = from ?? plan.startsOn ?? asOf;
  if (start > asOf) return 0;
  var asked = 0;
  final span = asOf.daysBetween(start) + 1;
  for (var i = 0; i < math.min(span, 3660); i++) {
    asked += _askedOn(plan, start.addDays(i), kinds, log, sefers, cycleUnit);
  }
  final covered = _covered(plan, sefers) ?? _refsFromMarks(plan, log);
  var done = 0;
  for (final ref in covered) {
    if (_learnedAsOf(log, plan.id, ref, asOf.addDays(1), requires)) done++;
  }
  final owed = asked - done;
  return owed < 0 ? 0 : owed;
}

/// Whether [ref] is learned for [planId] **by the end of the day before [asOf]**.
///
/// Two questions, both of which the app asks and this must answer the same way:
/// * does the plan hold a `done` mark on it (`R2`: a tick belongs to the plan that asked for it), and
/// * are the layers that count as learned all there — the caller's set when it supplied one, and
///   every layer learned when it did not.
///
/// **Cut off at [asOf], not read from now.** "Done by the day asked about" stops a plan reporting
/// itself finished on the day it finishes, which is the same rule the catch-up shortfall makes for
/// the same day.
bool _learnedAsOf(
  Log log,
  String planId,
  UnitRef ref,
  Day asOf,
  Set<String> Function(String seferId)? requires,
) {
  final layers = <String>{};
  var ticked = false;
  for (final m in log.forUnit(ref.$1, ref.$2)) {
    if (m.day >= asOf) continue;
    if (m.kind == MarkKind.undone) {
      layers.removeAll(m.layers);
      if (m.planId == planId) ticked = false;
    } else if (m.isLearning) {
      layers.addAll(m.layers);
      if (m.planId == planId && m.kind == MarkKind.done) ticked = true;
    }
  }
  if (!ticked || layers.isEmpty) return false;
  if (requires == null) return true;
  return layers.containsAll(requires(ref.$1));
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

/// `Plan.coveredUnits`, with a missing `endUnit` resolved from the sefer it names.
///
/// `R6`: a node scope with no stated end is "the rest of this sefer", and the ask already reads it
/// that way (`askFor` bounds it by `sefers.require(...).unitCount`). Reporting **no total** for the
/// same scope made a plan over a whole sefer show a bare count and no fraction — two answers about
/// one scope's size. A wrapping scope stays endless on purpose (`#41`), and a cycle scope is not a
/// set of units at all, so both keep `null`.
List<UnitRef>? _covered(Plan plan, SeferIndex sefers) {
  final known = plan.coveredUnits;
  if (known != null) return known;
  final out = <UnitRef>{};
  for (final item in plan.items) {
    final scope = item.scope;
    if (scope is! NodeScope || scope.wraps) return known;
    final sefer = sefers[scope.seferId];
    if (sefer == null) return known;
    final end = scope.endUnit ?? sefer.unitCount;
    for (var u = scope.startUnit; u <= end; u++) {
      out.add((scope.seferId, u));
    }
  }
  return out.isEmpty ? known : out.toList();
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
