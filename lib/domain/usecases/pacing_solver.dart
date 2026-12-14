import '../../core/day.dart';

/// The two questions a plan editor asks about pacing, answered from the plan's
/// own answers rather than from an average.
///
/// **`R8`: pacing is a check, never a source of amounts.** Nothing here writes a
/// day. A solver that decided amounts would be a fifth object answering "what
/// should I do today", and the four that already exist are the reason this
/// redesign happened. What this does is the arithmetic a *person* would do on
/// paper — "eight hundred blatt, fifty days, so sixteen a day" — and hands the
/// answer back for the editor to show. The rows stay the truth; the solver is a
/// reading of them.
///
/// **Open days, not calendar days.** The naive answer divides by the days between
/// two dates, which is wrong the moment a plan rests on Shabbos or asks nothing on
/// a fast: a hundred units over ten days that include two day-offs is 12.5 a day,
/// not 10. So the caller passes a function that answers the plan's own amount for
/// any day, and only days whose amount is above zero are counted. Days that ask
/// for nothing are skipped in both directions — they neither advance the work nor
/// eat the budget.
///
/// **A day that already asks more than needed still counts as one day.** A plan
/// inside its last stretch does not need the full rate on the final day, and the
/// arithmetic here says so: the finish is the day the remaining units reach zero,
/// not the day the full amount would fit.
class PacingSolver {
  const PacingSolver._();

  /// How far ahead [finishFor] will look before giving up.
  ///
  /// Two years of days is longer than any plan in the app and short enough that a
  /// pathological input (a plan that asks nothing on any day of the week, a
  /// finish date in the next century) returns null instead of looping. A silent
  /// infinite loop in a UI thread is the failure this bound exists to prevent.
  static const horizon = 730;

  /// The amount per open day that reaches [remaining] by the end of [finish],
  /// counting forward from [from].
  ///
  /// Returns null when there is nowhere to put the work: no remaining units (the
  /// plan is done, and "0 a day" is a strange thing to show), or no open day
  /// between the two dates (the plan rests every day of the window, which is a
  /// contradiction the caller has to voice — [noOpenDays] says which).
  ///
  /// The division rounds **up**: a plan that needs 12.5 a day needs 13, because
  /// the alternative is finishing a day late and being told it kept up.
  static PacingFit? forFinish({
    required int remaining,
    required Day from,
    required Day finish,
    required int Function(Day day) asksOn,
  }) {
    if (remaining <= 0) return null;
    if (finish < from) return null;
    var open = 0;
    for (var day = from; day <= finish; day = day + 1) {
      if (asksOn(day) > 0) open++;
    }
    if (open == 0) return null;
    final perDay = (remaining + open - 1) ~/ open;
    return PacingFit(perDay: perDay, openDays: open, finish: finish);
  }

  /// The day [remaining] units run out at [perDay], counting forward from
  /// [from] and skipping days the plan asks nothing on.
  ///
  /// Progress on a day is the plan's own amount and never more than what is left:
  /// a plan asking 20 a day with 5 units to go finishes that day, not two days
  /// later, because the last day's ask shrinks to what is actually owed. That is
  /// the same reading the ledger uses, which is what keeps "finishes on Tuesday"
  /// and the day sheet's own numbers from disagreeing.
  ///
  /// Returns null when the plan would not finish inside [horizon] — which usually
  /// means it asks nothing at all, and is worth saying rather than showing a date
  /// in 2061.
  static PacingFit? finishFor({
    required int remaining,
    required Day from,
    required int perDay,
    required int Function(Day day) asksOn,
  }) {
    if (remaining <= 0) return null;
    if (perDay <= 0) return null;
    var left = remaining;
    var open = 0;
    for (var i = 0; i <= horizon; i++) {
      final day = from + i;
      if (asksOn(day) <= 0) continue;
      open++;
      final today = perDay < left ? perDay : left;
      left -= today;
      if (left <= 0) {
        return PacingFit(perDay: perDay, openDays: open, finish: day);
      }
    }
    return null;
  }

  /// The amount per open day that reaches [remaining] by [finish], given a plan
  /// that asks a fixed amount on the days its rows open — the same answer
  /// [forFinish] gives, phrased for a caller that has no day-by-day predicate.
  ///
  /// Only for previews of a plan with no rows at all, where every calendar day is
  /// open. Any plan with rows must go through [forFinish], or a rest day will be
  /// counted as a working day and the answer will be quietly too low.
  static int perDayFlat({required int remaining, required int days}) =>
      days <= 0 || remaining <= 0 ? 0 : (remaining + days - 1) ~/ days;
}

/// One answer from [PacingSolver]: how much a day, over how many open days, until
/// when.
///
/// All three are returned together because a caller that shows one of them almost
/// always shows the others — "16 a day, finishing 3 Adar" — and because two
/// separate calls could disagree at the edges, which is the kind of disagreement
/// a person notices and cannot explain.
class PacingFit {
  const PacingFit({
    required this.perDay,
    required this.openDays,
    required this.finish,
  });

  /// The amount on each open day.
  final int perDay;

  /// How many days in the window ask for anything — not the number of calendar
  /// days. See [PacingSolver] on why the difference is the whole point.
  final int openDays;

  /// The day the work runs out.
  final Day finish;

  @override
  bool operator ==(Object other) =>
      other is PacingFit &&
      other.perDay == perDay &&
      other.openDays == openDays &&
      other.finish == finish;

  @override
  int get hashCode => Object.hash(perDay, openDays, finish);

  @override
  String toString() =>
      'PacingFit(perDay: $perDay, openDays: $openDays, finish: $finish)';
}
