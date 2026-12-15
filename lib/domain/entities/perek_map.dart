import 'catalog_node.dart';

/// **Where each perek of a sefer begins**, in the sefer's own unit numbers.
///
/// A perek is not a field of a sefer and not a unit of it: it is a *grouping over*
/// the units, the way a daf groups two amudim (`R18`). So the map is derived data
/// about the sefer, shipped beside the catalog and read from a table of contents
/// rather than recalled — an even split would put the wrong perek on the wrong daf
/// and be believed (`F2`).
///
/// **The boundary is placed on the daf it falls on, and that is exact at this
/// app's granularity.** The source table (`assets/catalog/perakim.json`) is in
/// printed references — `ברכות`' third perek starts at `17b` — because 253 of the
/// 579 mapped perakim begin on the *second* amud of a daf. This app counts dapim
/// (`CatalogNode.unitLabel == daf`), so a mark on unit 17 means the whole of daf 17
/// was learned, and the learner is inside the perek whose first amud is on daf 17.
/// Placing the boundary at "the daf its first amud falls on" is therefore the rule
/// that agrees with what a tick means — not a rounding, and not a guess.
///
/// Nothing here is stored: [PerekMap] is a function of (sefer, table of contents).
class PerekMap {
  const PerekMap({required this.node, required this.starts});

  final CatalogNode node;

  /// The first unit of each perek, **ascending**, numbered the way the sefer is:
  /// 2 for most masechtos, 1 for the Yerushalmi and for the sefers numbered from
  /// one. These are the same numbers a plan's range uses ([CatalogNode.unitOffset]
  /// is where the sefer begins), so nothing else in the app has to translate.
  final List<int> starts;

  int get perakim => starts.length;

  /// The first unit of the perek holding [unit], or null when [unit] is outside
  /// the map — before the first perek, or past the last one.
  int? startOf(int unit) {
    int? found;
    for (final start in starts) {
      if (start <= unit) {
        found = start;
      } else {
        break;
      }
    }
    return found;
  }

  /// The **last** unit of the perek holding [unit], or null when [unit] is outside
  /// the map.
  ///
  /// The last perek runs to the end of the sefer, which is the sefer's own number
  /// of units rather than the map's: a table of contents lists starts, and the
  /// length of the final perek is the sefer's to state.
  int? endOf(int unit) {
    final start = startOf(unit);
    if (start == null) return null;
    final last = node.unitOffset + node.unitCount - 1;
    for (final next in starts) {
      if (next > start) return next - 1;
    }
    return last;
  }

  /// **How many units are left in [unit]'s perek, counting [unit] itself** — what
  /// a "finish the perek" amount asks for (`R25`), and 1 on the perek's last unit.
  ///
  /// **The count is from the day before, not from today's marks** (`R25`, audit
  /// `F24`): the caller passes the position the user actually reached, so a tick
  /// today does not shrink the number while the day sheet is open under his
  /// finger. Null when [unit] is outside the map, which the caller must read as
  /// "this sefer has no perakim" and fall back to a rate rather than to 0.
  int? remainingFrom(int unit) {
    final end = endOf(unit);
    if (end == null || unit > end) return null;
    return end - unit + 1;
  }
}
