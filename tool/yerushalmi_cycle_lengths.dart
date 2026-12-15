// ignore_for_file: avoid_print
// The Yerushalmi's 39 daf counts, from the library the app computes its cycle with.
//
// The second source for `F25`: the bundled catalog's Yerushalmi daf counts were wrong on
// all 39 masechtos, and this walks one complete cycle through kosher_dart — the same
// `getDafYomiYerushalmi()` the app calls — to get the lengths independently of the
// Vilna table of contents `tool/extract_perakim.py` reads. The two agree position for
// position (38 exactly, and Berachos is 69 here against the edition's 68 — the one
// difference `test/data/yerushalmi_catalog_test.dart` records).
//
//     dart run tool/yerushalmi_cycle_lengths.dart
//
// The names this prints are **not** trustworthy and are printed anyway: kosher_dart's
// Yerushalmi name list is out of step with its length list (position 12 is called Moed
// Katan and is 92 dapim long, which is Shabbos). The lengths are what was read, and the
// names are here only because dropping them would hide that.
import 'package:kosher_dart/kosher_dart.dart';

void main() {
  // kosher_dart refuses the day before the first organised cycle, 1980-02-02.
  var day = DateTime.utc(1980, 2, 3);
  final first = <int, int>{};
  final last = <int, int>{};
  final names = <int, String>{};
  final order = <int>[];

  for (var i = 0; i < 2500; i++) {
    final daf = JewishCalendar.fromDateTime(day).getDafYomiYerushalmi();
    final masechta = daf.getMasechtaNumber() + 1;
    final dafNumber = daf.getDaf();
    if (dafNumber > 0) {
      // One full cycle: a second visit to the first masechta means it wrapped.
      if (first.containsKey(masechta) && masechta == 1 && order.length > 5) break;
      first.putIfAbsent(masechta, () => dafNumber);
      last[masechta] = dafNumber;
      names[masechta] = daf.getMasechtaTransliterated();
      if (order.isEmpty || order.last != masechta) order.add(masechta);
    }
    day = DateTime.utc(day.year, day.month, day.day + 1);
  }

  var total = 0;
  for (final masechta in order) {
    final length = last[masechta]! - first[masechta]! + 1;
    total += length;
    print('$masechta\t${names[masechta]}\t$length');
  }
  print('${order.length} masechtos, $total dapim');
}
