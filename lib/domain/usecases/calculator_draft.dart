import '../../core/day.dart';
import 'day_amount.dart';
import 'item_when.dart';
import 'learning_plan.dart';
import 'recurrence.dart';
import 'spillover.dart';

/// The calculator's question, asked of the model rather than of a second set of
/// formulas (`R8`).
///
/// The Calculator used to be its own engine: `Predictor` had a flat pace, a
/// Shabbos-aware pace and a cycle walk, and the calculator, the goal line and the
/// dashboard each called a different one of them for the same question. That is
/// the same shape as the four scheduling objects this redesign set out to
/// collapse, one layer down — the answer to "when do I finish" written three
/// times, in three arithmetics, agreeing by luck.
///
/// So the scratchpad is **a plan in miniature**. The two boxes on the screen are
/// rows: [perDay] is the plan's base amount, and [shabbos] is a row that speaks
/// about Saturday — the same row a plan would carry, read by the same
/// [DayAmount], walked by the same projection. Nothing here invents an amount:
/// [perDay] and [shabbos] are what the user typed, and the arithmetic that turns
/// them into a date is [PlanSchedule.projectedFinishDay]'s.
///
/// **A cycle is not expressible this way, and that is why the cycle mode still
/// calls [Predictor].** A cycle's amount depends on the day's *position* in the
/// cycle (`ordinal mod N`), which no `WhenRow` kind says — a five-day cycle drifts
/// across the week, so it is not a weekday row, and it is not a date row either
/// until you write one per day forever. Making it rows is step 8's mapping; until
/// then the one screen that offers a cycle is the one place that needs the older
/// walk, and it says so where it is called.
class CalculatorDraft {
  CalculatorDraft({required this.perDay, this.shabbos})
    : plan = LearningPlan(
        id: 'calculator',
        name: 'calculator',
        unitsPerDay: perDay,
        when: shabbos == null
            ? WhenTable.empty
            : WhenTable([
                WhenRow(
                  kind: WhenKind.weekday,
                  amount: shabbos,
                  weekday: DateTime.saturday,
                ),
              ]),
      );

  /// The amount on an ordinary day, as the user typed it.
  final int perDay;

  /// The amount on Shabbos, or null when the screen was not told one — which is
  /// not the same as `0`. Null means "every day is an ordinary day"; `0` means
  /// "nothing on Shabbos", and the difference is a whole projected date.
  final int? shabbos;

  /// The miniature plan the answers are computed from. Public because the row
  /// built here is worth asserting on in a test, and because a caller that wants
  /// to know *whether* a day is asked about should ask [asksOn] rather than
  /// rebuild the rule.
  final LearningPlan plan;

  /// Ten years of walking. Past this the sentence the calculator gives — "at that
  /// rate you never finish" — is the honest one a person would accept, and a walk
  /// that never ends is a readout that hangs on a keystroke.
  static const horizon = 3650;

  /// What this pace asks for on [day]. The plan's own rule, not a copy of it.
  int asksOn(Day day) => DayAmount.of(plan, _info(day));

  /// When [remaining] units are finished at this pace, or null if that is beyond
  /// [horizon].
  ///
  /// The walk starts at [from] and counts it as the first day, which is the same
  /// convention the projection the rest of the app uses has — a flat pace and a
  /// one-day-a-week pace therefore cannot disagree about whether today is spent.
  Day? finishFor({required int remaining, required Day from}) {
    if (remaining <= 0) return from;
    return PlanSchedule.projectedFinishDay(
      plan,
      remaining: remaining,
      info: _info,
      from: from,
      to: from + horizon,
    );
  }

  /// A day as the domain's rules see it. The Hebrew fields stay null: nothing
  /// here is a Hebrew-keyed row, and filling them would mean the domain reading a
  /// calendar (`R15`).
  static DayInfo _info(Day day) =>
      DayInfo(day: day, weekday: day.weekday, dayOfMonth: day.midnight.day);
}
