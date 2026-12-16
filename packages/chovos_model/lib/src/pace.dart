import 'day.dart';

/// How far ahead a pace is looked for before giving up.
///
/// Two years of days is longer than any plan in the app and short enough that a pathological input
/// — a plan that asks nothing on any day, a finish date in the next century — returns null instead
/// of looping. A silent infinite loop in a UI thread is the failure this bound prevents.
const int paceHorizon = 730;

/// One answer about pace: how much a day, over how many open days, until when.
class Fit {
  const Fit({
    required this.perDay,
    required this.openDays,
    required this.finish,
  });

  final int perDay;
  final int openDays;
  final Day finish;

  @override
  String toString() => 'Fit($perDay a day over $openDays days, to $finish)';
}

/// The amount per open day that reaches [remaining] by the end of [finish], counting forward from
/// [from].
///
/// **An open day is a day the plan asks for something** — the caller says which, because "asks
/// something" is a question about rows, kinds of day and the log, and a pace does not get to guess
/// it. Counting calendar days instead would treat a Shabbos rest as a working day and quietly
/// report a rate too low to be honest.
///
/// Null when there is nowhere to put the work: nothing remaining (the plan is done, and "0 a day" is
/// a strange thing to show), or no open day in the window (a plan that rests every day of it).
///
/// The division rounds **up**: a plan that needs 12.5 a day needs 13, because the alternative is
/// finishing a day late and being told it kept up.
Fit? paceFor({
  required int remaining,
  required Day from,
  required Day finish,
  required int Function(Day day) asksOn,
}) {
  if (remaining <= 0) return null;
  if (finish < from) return null;
  var open = 0;
  final span = finish.daysBetween(from);
  for (var i = 0; i <= span; i++) {
    if (asksOn(from.addDays(i)) > 0) open++;
  }
  if (open == 0) return null;
  final perDay = (remaining + open - 1) ~/ open;
  return Fit(perDay: perDay, openDays: open, finish: finish);
}

/// The day a plan finishes at [perDay] a day, counting forward from [from].
///
/// The inverse of [paceFor], and the half `Spillover.slide` promises: `slide` and `ignore` ask the
/// same amount on any given day, so what separates them is **where the plan ends**. A shortfall
/// pushed past the finish is absorbed on the days the plan actually asks for something, which is
/// why this walks a predicate rather than dividing by a rate.
///
/// Null when there is no pace to express — nothing remaining, or a rate of zero — and after
/// [paceHorizon] days of walking.
Fit? finishFrom({
  required int remaining,
  required Day from,
  required int perDay,
  required int Function(Day day) asksOn,
}) {
  if (remaining <= 0) return null;
  if (perDay <= 0) return null;
  var left = remaining;
  var open = 0;
  for (var i = 0; i <= paceHorizon; i++) {
    final day = from.addDays(i);
    if (asksOn(day) <= 0) continue;
    open++;
    left -= perDay < left ? perDay : left;
    if (left <= 0) return Fit(perDay: perDay, openDays: open, finish: day);
  }
  return null;
}
