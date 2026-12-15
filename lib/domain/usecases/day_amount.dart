import '../../core/day.dart';
import 'learning_plan.dart';
import 'recurrence.dart';

/// What a plan asks for on a given day.
///
/// One job, deliberately in its own type: a plan can now express "ten a day,
/// five on Tuesdays, nothing on the 4th", and the question "what does this day
/// want?" is asked from the calendar, the projection and eventually the day's
/// own screen. Three call sites asking a plan that question is exactly how three
/// different answers get written down.
///
/// **Precedence, most specific first:**
///
///     named date  >  weekday  >  kind of day  >  the plan's base amount
///
/// A named date is the most specific statement a user can make, so it wins
/// outright; a weekday is broader; a kind of day ("bein hazmanim", "Yom Tov") is
/// broader still — it is a name the user gave to a set of days, and the plan says
/// what to do on one; the base is what a day says when nothing else does.
///
/// **The kind of day is supplied, not looked up here.** This type is domain code
/// with no storage and no calendar (`R15`): whether today is bein hazmanim is a
/// fact the profile records about the world, so the caller passes the kinds that
/// cover the day and passes nothing when it has no profile to ask.
/// Overlapping entries are not conflicts at all — that is the point of a
/// hierarchy — so there is nothing to resolve and nothing to report.
///
/// **An amount of `0` is a real answer, not a missing one.** "Nothing on this
/// day" is how a day off is expressed, and it is what makes the chain
/// `dateAmounts[day] ?? weekdayAmounts[weekday] ?? unitsPerDay` correct with a
/// plain `??`: the lookup asks whether the *key* is present, never whether the
/// *value* is truthy. An implementation that reached for `0` as a sentinel, or
/// used `||` instead of `??`, would quietly turn every day off into an ordinary
/// day at the base amount.
class DayAmount {
  const DayAmount._();

  /// The units [item] calls for on the day [info] describes.
  ///
  /// **The item answers first (`R3`), and the plan is the fallback.** A row on the
  /// item is a statement about that item, made by the person who wrote it, and it
  /// must not be overruled by the plan's ordinary table — that is what lets one
  /// sefer in a chain keep its own pace without renaming the plan. An item that
  /// has said nothing inherits the plan's table, and a plan that has said nothing
  /// asks [LearningPlan.unitsPerDay].
  static int forItem(
    PlanItem item,
    LearningPlan plan,
    DayInfo info, {
    Set<String> dayTypes = const {},
    int? base,
  }) {
    // **A review step never inherits the plan's rate.** `R21` gives a derived
    // scope its amount as *the set* — the units whose last mark is old enough —
    // and that needs the log, which is not in this function's hands by design.
    // Falling through to the plan's rate would turn "review everything a week
    // old" into "review five units", a number nobody wrote and that reads as a
    // setting in force. `ReviewDue.of(...).length` is the answer, at the call
    // site that has the fold.
    if (item.isReview) return 0;
    // **The plan's own table, *not* [forPlan]**: that one sums the items, and an item
    // asking what to fall back on is not a question the sum can answer — asking it
    // would be the item calling itself. [base] is the same seam [of] has, for the
    // caller that knows a better number than the plan's stated rate (`R25`'s boundary).
    final fallback = of(plan, info, dayTypes: dayTypes, base: base);
    return item.when.rows.isEmpty
        ? fallback
        : item.when.amountFor(info.day, dayTypes, fallback: fallback);
  }

  /// The units [plan] itself calls for on the day [info] describes — the plan's
  /// own table, ignoring what its items say.
  ///
  /// The precedence is [WhenTable.amountFor]'s and nowhere else: the most specific
  /// matching `set` row wins, every matching `add` row is then added, and the base
  /// is [LearningPlan.unitsPerDay]. Reading it here rather than in the reader is
  /// what keeps the calendar, the day sheet and the projection from each having
  /// their own opinion about which row speaks for Friday.
  ///
  /// **[base] is for the caller that has a better number than [unitsPerDay].**
  /// `R25`'s boundary amount is one: "the rest of the perek" is only knowable with
  /// the log in hand, so it cannot be a field on the plan — the caller that has the
  /// fold passes it here, and the table still decides *whether* the base is what
  /// speaks on this day (a named date or a weekday row wins over it, `R3`). Left
  /// null, the base is the plan's own stated rate, which is what every caller
  /// without a log reads.
  static int of(
    LearningPlan plan,
    DayInfo info, {
    Set<String> dayTypes = const {},
    int? base,
  }) => plan.when.amountFor(
    info.day,
    dayTypes,
    fallback: base ?? plan.unitsPerDay,
  );

  /// How much **[plan] as a whole** asks for on the day — its own amount, or the
  /// sum of what its items ask when they speak for themselves.
  ///
  /// Two different questions, and callers need both: a projection row wants "how
  /// much does this plan want of me today", while the ledger ticks *items* and so
  /// asks [forItem]. Summing is the only composition that keeps the total equal to
  /// the parts; averaging would make a plan of three sefers ask less than any one
  /// of them.
  ///
  /// **No caller asks this today, and a caller that does wants to be sure it is
  /// the right question first.** The ledger gives a day [of] units and walks the
  /// ranges in order to fill them, so a chain of four sefarim at "ten a day" is
  /// ten units of the first sefer, not forty across all four — which means the
  /// sum is a statement about a *parallel* plan, and the app does not have one
  /// yet. Left here rather than deleted because splitting a day across items is
  /// the ledger's next question, and this is the composition it would need.
  static int forPlan(
    LearningPlan plan,
    DayInfo info, {
    Set<String> dayTypes = const {},
  }) {
    if (plan.items.isEmpty) return of(plan, info, dayTypes: dayTypes);
    var total = 0;
    for (final item in plan.items) {
      total += forItem(item, plan, info, dayTypes: dayTypes);
    }
    return total;
  }
}

/// Which kinds of day cover a date, as the caller knows them.
///
/// A function rather than a `Map<Day, Set<String>>` because the caller usually has
/// the assignments, not a map — and because a day that is asked about twice must
/// answer the same way, which a function makes the caller's job to keep honest.
typedef DayTypesOf = Set<String> Function(Day day);

/// No kinds, for the callers that have no profile to ask (`R15`: the model has no
/// calendar, so "bein hazmanim" is never guessed).
Set<String> noDayTypes(Day day) => const {};
