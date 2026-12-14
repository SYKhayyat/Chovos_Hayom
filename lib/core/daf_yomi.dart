import 'package:kosher_dart/kosher_dart.dart';

import '../domain/usecases/learning_cycle.dart';

/// A cycle the app can compute from the Hebrew calendar itself, rather than from
/// a start date and a unit count.
///
/// These are the only cycles shipped as built-ins, and deliberately so: their
/// schedules come from kosher_dart's calendar arithmetic, which accounts for
/// things a "start date + units per day" model cannot (the 2011 change to
/// Shekalim's daf count, leap years, and so on). Every other cycle — Mishna
/// Yomi, Rambam Yomi, Amud Yomi, a yeshiva's own seder — is a
/// [SequentialCycle] the user defines, because the app cannot derive those
/// authoritatively and inventing a start date for one would be worse than
/// leaving it out.
/// Today's daf, in the two numbers the cycle itself uses: which masechta it is
/// (1..40, **in cycle order**) and the daf as printed.
///
/// **Numbered, not named**, and that is the whole point. `kosher_dart` spells
/// several masechtos differently from the bundled catalog — `Beitzah`/`Beitza`,
/// `Megillah`/`Megilla`, `Gitn`/`Gittin`, `Arachin`/`Erchin`, `Midos`/`Middos`,
/// nine of them — so any mapping keyed on the name would be a table of
/// misspellings waiting for the next one. Both lists come from the same
/// KosherJava ordering, so the position is the reliable fact and the name is
/// the thing to show.
({int masechta, int daf})? dafYomiBavliOn(DateTime day) {
  try {
    final daf = JewishCalendar.fromDateTime(day).getDafYomiBavli();
    // **`getMasechtaNumber()` counts from zero** — it is an index into the
    // library's own masechta list, not an ordinal a person would say — so it is
    // shifted here once, at the boundary, rather than at every call site. A
    // caller who skipped the shift would read Berachos as "masechta 0" and get a
    // null, which is the loud version; the quiet version is every position one
    // masechta early.
    final masechta = daf.getMasechtaNumber() + 1;
    final unit = daf.getDaf();
    // The calculator answers 0 for a day outside a cycle rather than throwing.
    if (unit <= 0 || masechta < 1) return null;
    return (masechta: masechta, daf: unit);
  } catch (_) {
    // Before the first cycle (1923), or otherwise out of range.
    return null;
  }
}

class CalendarCycle {
  const CalendarCycle({
    required this.id,
    required this.name,
    required this.description,
    required this.unitsOn,
  });

  final String id;
  final String name;
  final String description;

  /// What this cycle calls for on a given date. Empty if the date is outside it.
  final List<CycleDay> Function(DateTime) unitsOn;

  static const bavliId = 'daf-yomi-bavli';
  static const yerushalmiId = 'daf-yomi-yerushalmi';

  /// Every calendar-computed cycle, in the order they're shown.
  static const all = <CalendarCycle>[
    CalendarCycle(
      id: bavliId,
      name: 'Daf Yomi (Bavli)',
      description: 'One daf of Talmud Bavli a day',
      unitsOn: _bavli,
    ),
    CalendarCycle(
      id: yerushalmiId,
      name: 'Daf Yomi (Yerushalmi)',
      description: 'One daf of Talmud Yerushalmi a day',
      unitsOn: _yerushalmi,
    ),
  ];

  static List<CycleDay> _bavli(DateTime date) {
    try {
      final daf = JewishCalendar.fromDateTime(date).getDafYomiBavli();
      return [
        CycleDay(
          sefer: daf.getMasechtaTransliterated(),
          seferHebrew: daf.getMasechta(),
          unit: daf.getDaf(),
        ),
      ];
    } catch (_) {
      // Before the cycle began (1923), or otherwise out of range.
      return const [];
    }
  }

  static List<CycleDay> _yerushalmi(DateTime date) {
    try {
      final daf = JewishCalendar.fromDateTime(date).getDafYomiYerushalmi();
      // Yom Kippur and Tisha B'Av are skipped in the Yerushalmi cycle; the
      // calculator reports daf 0 for them.
      if (daf.getDaf() <= 0) return const [];
      return [
        CycleDay(
          sefer: daf.getMasechtaTransliterated(),
          seferHebrew: daf.getMasechta(),
          unit: daf.getDaf(),
        ),
      ];
    } catch (_) {
      return const [];
    }
  }
}
