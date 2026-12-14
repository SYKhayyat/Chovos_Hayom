import '../../core/day.dart';
import 'day_amount.dart';
import 'fold_log.dart';
import 'learning_plan.dart';
import 'recurrence.dart';

/// One unit a review item is owed, with the date its age is counted from.
///
/// A value type: the review day's list compares and rebuilds on it, and two
/// units of the same sefer must not be confusable for one another.
class ReviewUnit {
  const ReviewUnit({
    required this.nodeId,
    required this.unitIndex,
    required this.lastAt,
    required this.ageDays,
  });

  final String nodeId;
  final int unitIndex;

  /// When the plan's own mark last touched this unit, learning or reviewing.
  final DateTime lastAt;

  /// How many days before the review day that was — the number the window is
  /// compared against, and the number worth showing.
  final int ageDays;

  @override
  bool operator ==(Object other) =>
      other is ReviewUnit &&
      other.nodeId == nodeId &&
      other.unitIndex == unitIndex &&
      other.lastAt == lastAt &&
      other.ageDays == ageDays;

  @override
  int get hashCode => Object.hash(nodeId, unitIndex, lastAt, ageDays);

  @override
  String toString() => 'ReviewUnit($nodeId $unitIndex, ${ageDays}d)';
}

/// What a review item is owed on a day, from its window sizes (`R20`, `R21`).
///
/// **A window is a minimum age, not a band.** A unit is due when the plan's own
/// last mark on it is at least *w* days old, for any *w* in the list. There is no
/// missed-window deadline and no stored due date: a review you skipped is still
/// owed tomorrow, which is the only behaviour that survives a busy week.
///
/// **A review restarts the clock**, because the review is itself a mark — so a
/// unit learned on day 1 is due on day 8, and reviewed on day 8 it is due again
/// on day 38, not on day 31. That is what "every 30 days" means to a person, and
/// it is why the age is read from `LogFold.touchedAtByPlan` and not from
/// `doneAtByPlan`, which a review deliberately leaves alone.
///
/// **Windows union and deduplicate**: a unit 200 days old is one unit, not three.
/// One unit is one unit (#50), extended to a list.
///
/// **Nothing here is stored and nothing here is asked.** The due set is a fold
/// over the plan's own marks (`R2`), so a plan may review itself, and two plans
/// cannot review each other into a loop — no review ever creates work for another
/// review to consume.
///
/// This is **not** the scheduler that was deleted. That one decided when a unit
/// *should* come back and needed a stored date per unit to do it; its state had
/// to be right from day one or it quietly lied. Here the user writes the windows
/// on a review item, they are read as ages against the log, and the due set is
/// recomputed from the same events that every other screen reads. No policy is
/// hidden in the app, and skipping a day cannot corrupt anything, because there
/// is nothing to corrupt.
class ReviewDue {
  const ReviewDue._();

  /// The units [planId] should review on [day], **most overdue first**.
  ///
  /// Oldest first because that is the order the work should be done in and the
  /// order a person would say it — and ties break on node then unit so the list
  /// is stable across rebuilds rather than depending on map iteration.
  static List<ReviewUnit> of({
    required String planId,
    required LogFold fold,
    required Day day,
    required List<int> windows,
  }) {
    if (windows.isEmpty) return const [];

    final out = <ReviewUnit>[];
    fold.touchedByPlan(planId).forEach((nodeId, byUnit) {
      byUnit.forEach((unit, lastAt) {
        final age = day.ordinal - Day.of(lastAt).ordinal;
        // Windows union: `any`, not one entry per window.
        if (!windows.any((w) => age >= w)) return;
        out.add(
          ReviewUnit(
            nodeId: nodeId,
            unitIndex: unit,
            lastAt: lastAt,
            ageDays: age,
          ),
        );
      });
    });

    out.sort((a, b) {
      final byAge = b.ageDays.compareTo(a.ageDays);
      if (byAge != 0) return byAge;
      final byNode = a.nodeId.compareTo(b.nodeId);
      return byNode != 0 ? byNode : a.unitIndex.compareTo(b.unitIndex);
    });
    return out;
  }

  /// Everything **all** of [plan]'s review steps are owed on [day], once.
  ///
  /// The plan screen asks this: a plan may carry several review steps (one per
  /// window, one per sefer being learned) and a reader wants the day's chazara
  /// as one list rather than one list per step. Units cannot repeat across
  /// steps — a node and a unit are the same unit wherever the question is asked
  /// — so the union is a deduplication and not a sum.
  ///
  /// Sorted the same way [of] sorts, because the order a review is done in does
  /// not depend on which step asked for it.
  static List<ReviewUnit> forPlan({
    required LearningPlan plan,
    required LogFold fold,
    required Day day,
    required DayInfo info,
    Set<String> dayTypes = const {},
  }) {
    final seen = <(String, int)>{};
    final out = <ReviewUnit>[];
    for (final item in plan.items) {
      if (!item.isReview || item.windows.isEmpty) continue;
      if (!asksOn(item, plan, info, dayTypes)) continue;
      final due = of(
        planId: item.reviewOf!,
        fold: fold,
        day: day,
        windows: item.windows,
      );
      for (final unit in due) {
        if (!seen.add((unit.nodeId, unit.unitIndex))) continue;
        out.add(unit);
      }
    }
    out.sort((a, b) {
      final byAge = b.ageDays.compareTo(a.ageDays);
      if (byAge != 0) return byAge;
      final byNode = a.nodeId.compareTo(b.nodeId);
      return byNode != 0 ? byNode : a.unitIndex.compareTo(b.unitIndex);
    });
    return out;
  }

  /// Whether [item] asks for its chazara on [info]'s day at all.
  ///
  /// **A review step with no rows rests on the day the plan rests**; one with
  /// rows is asked in its own words, and the fallback is **0** rather than the
  /// plan's rate — a step may review on a day the learning does not run, and a
  /// step that had to inherit the learning's calendar could not say so. This
  /// lives here rather than in the ledger because the plan screen asks the same
  /// question, and two answers to it would be two sets of rows on two screens.
  static bool asksOn(
    PlanItem item,
    LearningPlan plan,
    DayInfo info,
    Set<String> dayTypes,
  ) => item.when.rows.isEmpty
      ? DayAmount.of(plan, info, dayTypes: dayTypes) > 0
      : item.when.amountFor(info.day, dayTypes, fallback: 0) > 0;

  /// The day a unit first becomes due under [windows] — its age's smallest
  /// window from [lastAt] — so a screen can say *when* rather than only *whether*.
  ///
  /// Null for an empty window list, which is a review item that has not said
  /// what it wants rather than one owed everything.
  static Day? dueOn({required DateTime lastAt, required List<int> windows}) {
    if (windows.isEmpty) return null;
    final least = windows.reduce((a, b) => a < b ? a : b);
    return Day.of(lastAt) + least;
  }
}
