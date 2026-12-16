import 'day.dart';
import 'plan.dart';

/// What a **table of rows** says the amount is on [day]: the row resolution alone, with no plan, no
/// scope and no log.
///
/// This is the part of a plan that is arithmetic about *dates* rather than about work: a named date,
/// a run of days, a weekday, a kind of day, or every day, with `set` and `add` rows composed by one
/// rule. It lives here because it is asked by readers that hold a table and nothing else — an editor
/// drawing the amounts of a month, a solver projecting a rate — and because a second answer to it,
/// anywhere, is the kind of disagreement this package exists to prevent.
///
/// **Two questions, answered separately, because they are not the same question.**
///
/// *What is the amount?* The most specific matching `set` row, and among equally specific rows the
/// **last** one in the table, so a correction added yesterday overlays the row added last month
/// without rewriting history (`R17`).
///
/// *What adjustments apply?* All of them, whatever their specificity. "One more than whatever else
/// applies this week" is a statement about the week, not a competing answer about Friday, so a more
/// specific `set` does not silence it. Summing is the only composition that satisfies both that and
/// the ordinary case of a single `set` row.
///
/// [base] is what the table says nothing about — the plan's stated rate. A winning row of `0`
/// is a deliberate day off and is not the same as having no matching row at all (`R4`), which is why
/// the fallback is only ever used when no row decides.
///
/// A **boundary** row cannot be answered here: "the rest of the perek" needs the position, which
/// needs the log. A caller holding only a table gets [base] for such a row rather than a number
/// invented from it — and a caller with the log asks the plan, not this function.
int rowsAmount(
  Iterable<Row> rows,
  Day day, {
  Set<String> kinds = const {},
  HebrewDate? hebrewDate,
  int base = 0,
}) {
  Row? setter;
  var adjusted = 0;
  for (final row in rows) {
    if (!row.inForceOn(day)) continue;
    if (!row.matches(day, kinds, hebrewDate: hebrewDate)) continue;
    if (row.op == RowOp.add) {
      if (row.amount case CountAmount(:final units)) adjusted += units;
      continue;
    }
    // **Later wins among equals** (`R17`): the table is append-ordered, so "the row added
    // yesterday" is the one that decides, and a row of `0` added today is a day off rather than a
    // missing answer.
    if (setter == null || row.when.specificity >= setter.when.specificity) {
      setter = row;
    }
  }
  final stated = switch (setter?.amount) {
    CountAmount(:final units) => units,
    BoundaryAmount() || null => base,
  };
  final total = stated + adjusted;
  return total < 0 ? 0 : total;
}
