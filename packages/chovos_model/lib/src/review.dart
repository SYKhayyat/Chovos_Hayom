import 'day.dart';
import 'log.dart';

/// The units a plan should review on [day], from its window sizes.
///
/// **A window is a minimum age, not a band** (`R20`): a unit is due when its most recent **plan**
/// mark is at least *w* days old, for any *w* in the list. There is no missed-window deadline —
/// a review you skipped is still owed tomorrow — and no stored due date, because the age is a fold
/// over the log.
///
/// **A review restarts the clock**: the review is itself a mark, so a unit learned on day 1 and
/// reviewed on day 8 is due again on day 38, not on day 31. That is what "every 30 days" means to a
/// person.
///
/// Review reads **marks, never asks** (`R5`), which is why a plan may review itself and why two plans
/// cannot review each other into a loop.
List<UnitRef> reviewDue({
  required String ofPlanId,
  required Log log,
  required Day day,
  required List<int> windows,
}) {
  if (windows.isEmpty) return const [];

  final last = <UnitRef, Day>{};
  for (final m in log.forPlan(ofPlanId)) {
    if (!m.isLearning) continue;
    final key = (m.seferId, m.unit);
    final seen = last[key];
    if (seen == null || m.day > seen) last[key] = m.day;
  }

  final out = <UnitRef>[];
  for (final entry in last.entries) {
    // **An un-learned unit has nothing to review.** Its marks are still in the log — the `done`
    // that was taken back is history, not a claim — so "the last learning mark" would keep a unit
    // due forever after its owner withdrew it. The unit being learned *now* is the question, and
    // `isDone` answers it with the same per-layer rule the grid uses.
    if (!log.isDone(entry.key.$1, entry.key.$2)) continue;
    final age = day.daysBetween(entry.value);
    // Windows union: a unit 200 days old is one unit, not three.
    if (windows.any((w) => age >= w)) out.add(entry.key);
  }
  out.sort((a, b) {
    final bySefer = a.$1.compareTo(b.$1);
    return bySefer != 0 ? bySefer : a.$2.compareTo(b.$2);
  });
  return out;
}
