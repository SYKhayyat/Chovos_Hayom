import 'item_when.dart';
import 'learning_plan.dart';

/// **What a plan says about how much it wants, when the answer is "nothing at all"**
/// (`S19`, `R24`).
///
/// A plan that asks for nothing is not a bug in itself — a plan being built, or one
/// whose days were all taken off, is a legitimate state and the app must not delete it.
/// What it must not do is *report* it as an ordinary plan: "Units per day: 0 · Every
/// day" reads like a rate, and a user who sees an empty calendar under it has no way
/// to tell whether the app is broken or the plan says zero.
///
/// **This is a question about the plan and not about the log**, which is why it lives
/// here rather than in [PlanStanding]: the standing needs a fold and answers "how is it
/// going", while this needs only the plan and answers "will it ever ask for anything".
/// A plan that is *owed* nothing today is a different fact and is already said by the
/// day sheet.
class PlanHealth {
  const PlanHealth._();

  /// True when [plan] cannot ask for a unit on any day.
  ///
  /// Three ways a plan can still ask, each of which makes this false:
  ///
  /// * a **base rate** above zero ([LearningPlan.unitsPerDay]);
  /// * a **`set` row** anywhere above zero, on the plan or on any step;
  /// * an **`add` row**, which raises whatever the base is — a plan of "0 a day, plus
  ///   five on Fridays" asks on Fridays, and reading it as nothing would hide the one
  ///   day it fires;
  /// * a **boundary** (`R25`), whose amount only the log knows and which is never
  ///   zero by construction.
  ///
  /// A **review step** is not counted either way: what it asks is the set the log says
  /// is due (`R21`), so it can ask for nothing today and everything next week, and a
  /// plan is not "asks nothing" for having one.
  static bool asksNothing(LearningPlan plan) {
    if (plan.unitsPerDay > 0) return false;
    if (plan.until != null) return false;
    if (_speaks(plan.when)) return false;
    for (final item in plan.items) {
      if (item.isReview) continue;
      if (item.until != null) return false;
      if (_speaks(item.when)) return false;
    }
    return true;
  }

  /// Whether a table can raise a day above zero: an `add` row, or a `set` row with a
  /// positive amount.
  static bool _speaks(WhenTable table) =>
      table.rows.any((row) => row.add || row.amount > 0);
}
