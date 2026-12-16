import '../../core/day.dart';
import 'learning_plan.dart';
import 'recurrence.dart';

/// **The one question a solver may not answer for itself**: how many units this
/// plan asks on this day, with the log in hand.
///
/// [DayAmount] answers from the plan alone, which is right for a rate and wrong for
/// a boundary (`R25`): "the rest of the perek" has no value until the log says where
/// the learner has reached. A solver that walks days — the rate, the shortfall, the
/// target — needs that same answer per day, and handing it a `Catalog`, a `LogFold`
/// and a perek table so it can re-derive the question is how a fourth answer to
/// "what does this plan ask" gets written. It takes this instead.
///
/// **A tear-off, not an interface.** `PlanAsks.amountFor` — the session's own door —
/// has exactly this shape, so a provider passes `asks.amountFor` and a test passes a
/// literal. Left null, a solver falls back to `DayAmount.of` and reads the stated
/// rate, which is what every caller without a log does.
///
/// **When it is given, it is the whole answer for the day.** It already carries the
/// kinds of day (`R15`), so a solver must not add its own `dayTypes` on top — that
/// is how the two would disagree about a Friday.
typedef AskAmount = int Function(LearningPlan plan, Day day);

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

  /// The units [plan] itself calls for on the day [info] describes — the plan's
  /// own table, ignoring what its items say.
  ///
  /// The precedence is the package's (`model.rowsAmount`, through [WhenTable.amountFor]) and
  /// nowhere else: the most specific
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
