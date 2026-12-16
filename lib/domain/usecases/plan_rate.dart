import 'package:chovos_model/chovos_model.dart' as model;

import '../../core/day.dart';
import '../entities/catalog.dart';
import '../entities/layer.dart';
import '../entities/perek_map.dart';
import 'layer_roles.dart';
import 'learning_plan.dart';
import 'plan_run.dart';
import 'plan_to_model.dart';

/// Where one plan stands and how fast it is moving.
///
/// **Per plan, never summed.** A day routinely runs several — Daf Yomi *and*
/// seven blatt of a different masechta — and they fall behind independently, so
/// an aggregate would hide exactly the plan that is behind. That is the whole
/// reason this is a value type per plan rather than a row on a report.
///
/// **A fold reader, like [PlanRunProgress] beside it.** Everything here is read
/// out of the log and never stored: asking "am I keeping up" must not be a
/// number that can disagree with what was actually learned, and a stored rate is
/// a number that can.
class PlanStanding {
  const PlanStanding({
    required this.done,
    required this.total,
    required this.activeDays,
    required this.askedPerDay,
    required this.averagePerDay,
    required this.recentPerDay,
    required this.recentDays,
    required this.since,
    this.coversNothing = false,
  });

  /// A plan that names nothing to work through: no sefer in its sequence and no
  /// assignment target either.
  const PlanStanding.empty()
    : done = 0,
      total = null,
      activeDays = 0,
      askedPerDay = null,
      averagePerDay = null,
      recentPerDay = null,
      recentDays = 0,
      since = null,
      coversNothing = true;

  /// Units done by the day asked about. Never a fraction on its own — see [total].
  final int done;

  /// How many units the plan covers, or **null when it has no total**: a range
  /// that wraps, one with no end, or nothing to cover at all.
  ///
  /// Null and not zero, and the difference is the whole point: zero would read
  /// as "there is nothing to do", which is a different statement from "there is
  /// no end to count to".
  final int? total;

  /// The days in the averaging window that the plan actually asked for
  /// something on — the denominator of every rate here.
  ///
  /// **Active days, not calendar days, and that is the rule that keeps the rate
  /// honest.** A plan that fires only on Shabbos and asks ten a Shabbos, kept up
  /// on perfectly, would average 10 ÷ 7 against an asked 10 — and the screen
  /// would say it was running at one seventh of the rate the user set. A
  /// deliberate day off counts in neither side: it asked for nothing, so there
  /// was nothing to fall behind on.
  final int activeDays;

  /// What the plan asked for, per active day, over the whole window.
  ///
  /// Averaged rather than read off `unitsPerDay`, so the weekday and date
  /// overrides land in it: a plan that asks 7 and 3 on Fridays is asked 5.9, and
  /// reporting 7 would make a light-Friday plan look behind for no reason.
  ///
  /// Null when the window holds no day the plan asked for anything on — which
  /// is a real state for a plan whose start date has arrived but whose rule does
  /// not fire until next month, and is not the same claim as asking for zero.
  final double? askedPerDay;

  /// What is actually being done, per active day, over the whole window.
  ///
  /// Null when there is no window to average over — a plan that started today,
  /// or has never been worked on.
  final double? averagePerDay;

  /// The same rate over the last [recentDays] days.
  final double? recentPerDay;

  /// How many days the recent figure actually spans. Fewer than the window on a
  /// young plan, which is the whole reason a recent window on its own is noisy.
  final int recentDays;

  /// The first day of the window runs from.
  final Day? since;

  /// Whether the plan names nothing to work through at all. See [isEmpty].
  final bool coversNothing;

  /// True when the plan names nothing to work through, so there is nothing here
  /// to report — and nothing for a screen to invent a number about.
  ///
  /// **Its own flag rather than inferred from [since] and [total].** Both are
  /// also null for a plan that *does* name a sefer and simply has not been worked
  /// on yet, and reading that as "names nothing" tells a user who has a perfectly
  /// good plan to go and add a sefer they already added. Those are three states —
  /// covers nothing, covers something, worked on none of it — and a screen needs
  /// to say a different thing about each.
  bool get isEmpty => coversNothing;

  /// True when the plan has an end, and so can be a fraction.
  bool get isFinite => total != null;

  /// Whether the plan has been finished.
  ///
  /// False for an endless plan even when every unit is currently marked done: it
  /// has no end, so there is nothing to have finished.
  bool get isComplete => total != null && done >= total!;

  /// Whether work is going in more slowly than the plan asks for.
  ///
  /// **The recent figure, not the whole-plan average**, because that is the one
  /// that answers the question the screen is opened for: a plan that started
  /// well and stopped is behind, and a whole-plan average would average the
  /// good start into the answer.
  ///
  /// False when there is no rate to judge — a fresh plan is not behind, it has
  /// not started, and neither is one whose window held no active day.
  bool get isBehind {
    final rate = recentPerDay;
    final asked = askedPerDay;
    if (rate == null || asked == null || asked <= 0) return false;
    return rate < asked;
  }

  @override
  bool operator ==(Object other) =>
      other is PlanStanding &&
      other.done == done &&
      other.total == total &&
      other.activeDays == activeDays &&
      other.askedPerDay == askedPerDay &&
      other.averagePerDay == averagePerDay &&
      other.recentPerDay == recentPerDay &&
      other.recentDays == recentDays &&
      other.since == since &&
      other.coversNothing == coversNothing;

  @override
  int get hashCode => Object.hash(
    done,
    total,
    activeDays,
    askedPerDay,
    averagePerDay,
    recentPerDay,
    recentDays,
    since,
    coversNothing,
  );

  @override
  String toString() =>
      'PlanStanding(done: $done of ${total ?? 'no total'}, '
      'average: $averagePerDay, recent: $recentPerDay, asked: $askedPerDay)';
}

/// How fast a plan is actually moving, against how fast it says it should.
///
/// **The rate is the answer to "am I keeping up?", and the calendar cannot give
/// it.** The calendar says what a day asks for; only the log says what happened,
/// and "a plan asking 7 blatt a day that you have been doing 3 on is a plan
/// about to fall behind" is a comparison between those two and nothing else shows
/// it.
class PlanRate {
  const PlanRate._();

  /// How far back the recent rate looks, in days.
  ///
  /// **A week, and both figures are reported rather than one.** A whole-plan
  /// average hides a plan that started well and stopped; a recent window is
  /// noisy on a plan three days old. Showing one of them picks a side of that
  /// trade, and this is the only place in the app where the two answers
  /// disagree — so the screen shows both, each named with the window it covers,
  /// and the user reads the one that answers their question.
  static const recentWindow = 7;

  /// Where [plan] stands as of [asOf], and how fast it is moving.
  ///
  /// **Answered by the model package** (adoption step 5). The arithmetic that
  /// used to live here — the window, the unit-day count, the two rates, the
  /// denominator of days the plan actually asked for — is `standingFor`'s, and
  /// `standing_parity_test` holds the two to the same number on the same day
  /// across eight shapes before this file stopped computing.
  ///
  /// What is still the app's:
  ///
  /// * **[PlanStanding.coversNothing]**, which the package cannot say. A plan
  ///   that names no sefer has no scope at all, and the conversion refuses it; the
  ///   flag is kept because the screens still have to tell "you have no page to
  ///   put a rate on" from "there is no end to count to".
  /// * **Which layers count as learned** ([layers]), supplied rather than
  ///   assumed — the same shape as the calendar the package is not allowed to
  ///   know (`R15`). A daf with only a mefaresh ticked is not a daf learned, and
  ///   a rate that counted it would report a plan further along than the page
  ///   behind it.
  ///
  /// [asOf] is the day being asked about and is **excluded from the window**, so
  /// the average runs over whole days rather than over one that is still
  /// happening. A shortfall is the opposite and deliberately so: it is asked for
  /// on the day it happens and wants that day's work counted.
  static PlanStanding of(
    LearningPlan plan,
    Catalog catalog,
    model.Log log,
    Day asOf, {
    LayerRoles? layers,
    model.SeferIndex? sefers,
    model.DayKinds kinds = const model.DayKinds(),
    int recentDays = recentWindow,
    PerekMap? Function(String nodeId)? perakim,
  }) {
    // **Nothing to measure, and said so rather than reported as zero.**
    // `totalUnits` is null for three different reasons — wraps, no end, and
    // names-nothing — and only the ranges can tell them apart. Reading the first
    // as the second is how a schedule with no sefer in it would be reported as
    // an infinite plan with nothing done, which is a lie about a real plan.
    if (PlanRange.rangesOf(plan, catalog).every((r) => r == null)) {
      return const PlanStanding.empty();
    }

    final converted = PlanToModel.of(plan, catalog, perakim: perakim);
    final standing = model.standingFor(
      plan: converted,
      log: log,
      sefers: sefers ?? SeferIndexOf.of(catalog, perakim: perakim),
      kinds: kinds,
      asOf: PlanToModel.dayOf(asOf.midnight),
      recentDays: recentDays,
      requires: (seferId) =>
          layers?.requiredFor(seferId) ?? const {mainLayerId},
    );

    return PlanStanding(
      done: standing.doneUnits,
      total: standing.totalUnits,
      activeDays: standing.activeDays,
      askedPerDay: standing.askedPerDay,
      averagePerDay: standing.ratePerDay,
      recentPerDay: standing.recentPerDay,
      recentDays: standing.recentDays,
      since: standing.since == null ? null : Day(standing.since!.ordinal),
    );
  }
}
