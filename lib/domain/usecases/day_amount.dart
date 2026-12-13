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

  /// The units [item] calls for on the day [info] describes — the item's own
  /// rows first (`R3`), and the plan's older fields behind them.
  ///
  /// The item is the thing that knows when it asks; the plan's `unitsPerDay` is
  /// what an item that has not said inherits. Reading the item first is what lets
  /// one item in a plan change pace without renaming the whole plan, which is the
  /// request the four parallel fields could not serve.
  static int forItem(
    PlanItem item,
    LearningPlan plan,
    DayInfo info, {
    Set<String> dayTypes = const {},
  }) => item.when.rows.isEmpty
      ? of(plan, info, dayTypes: dayTypes)
      : item.when.amountFor(info.day, dayTypes, fallback: plan.unitsPerDay);

  /// The units [plan] calls for on the day [info] describes.
  static int of(
    LearningPlan plan,
    DayInfo info, {
    Set<String> dayTypes = const {},
  }) =>
      plan.dateAmounts[info.day] ??
      plan.weekdayAmounts[info.weekday] ??
      _dayTypeAmount(plan, dayTypes) ??
      plan.unitsPerDay;

  /// The amount of the **last** kind in the plan's own order that covers the day.
  ///
  /// Two kinds can cover one day — Shabbos and bein hazmanim overlap for weeks at
  /// a time — and two amounts for one day is a question the plan has already
  /// answered by listing its kinds in the order the user wrote them. Taking the
  /// last one is that order, read literally. Taking the first, or picking by
  /// amount, would answer a question the user did not ask and could not see.
  static int? _dayTypeAmount(LearningPlan plan, Set<String> dayTypes) {
    if (dayTypes.isEmpty || plan.dayTypeAmounts.isEmpty) return null;
    int? found;
    for (final entry in plan.dayTypeAmounts.entries) {
      if (dayTypes.contains(entry.key)) found = entry.value;
    }
    return found;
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
