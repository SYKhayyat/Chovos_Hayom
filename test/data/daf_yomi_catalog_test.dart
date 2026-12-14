import 'dart:io';

import 'package:chovos_hayom/core/daf_yomi.dart';
import 'package:chovos_hayom/data/catalog/json_catalog_repository.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kosher_dart/kosher_dart.dart';

/// The bundled catalog's Shas must be **the Daf Yomi cycle**, in order.
///
/// A built-in Daf Yomi plan is one item over the whole Bavli that wraps: its
/// position on a day is "however many dafim of the cycle have gone by". That
/// only means anything if the catalog's leaves are the cycle — the same
/// masechtos, in the same order, with the same daf counts. The catalog was not:
/// `Shekalim` was absent, `Kinnim` and `Middos` were absent, `Tamid` counted 9
/// dapim instead of 8, and `Rosh Hashana` sat before `Yoma` where the cycle puts
/// it after `Beitza`. The sum was 2,684 against the cycle's 2,711, and a plan
/// built on it would have put the wrong daf on the wrong day for a year while
/// looking perfectly reasonable.
///
/// **The table below is the published cycle, not a derivation.** Counts are from
/// the standard Vilna pagination as the current cycles use it; the three last
/// masechtos of Kodashim (`Meilah`, `Kinnim`, `Tamid`, `Middos`) share one
/// pagination run, which is why their `unitOffset`s continue `Meilah`'s instead
/// of restarting at 2. `Shekalim` is 21 dapim in the edition the cycle has used
/// since the count changed; a catalog edited against an older printing would
/// disagree here and should be argued with rather than quietly changed.
const _cycle = <(String, int)>[
  ('Berachos', 63),
  ('Shabbos', 156),
  ('Eruvin', 104),
  ('Pesachim', 120),
  ('Shekalim', 21),
  ('Yoma', 87),
  ('Sukkah', 55),
  ('Beitza', 39),
  ('Rosh Hashana', 34),
  ('Taanis', 30),
  ('Megilla', 31),
  ('Moed Katan', 28),
  ('Chagiga', 26),
  ('Yevamos', 121),
  ('Kesuvos', 111),
  ('Nedarim', 90),
  ('Nazir', 65),
  ('Sotah', 48),
  ('Gittin', 89),
  ('Kiddushin', 81),
  ('Bava Kama', 118),
  ('Bava Metzia', 118),
  ('Bava Basra', 175),
  ('Sanhedrin', 112),
  ('Makkos', 23),
  ('Shevuos', 48),
  ('Avodah Zarah', 75),
  ('Horayos', 13),
  ('Zevachim', 119),
  ('Menachos', 109),
  ('Chullin', 141),
  ('Bechoros', 60),
  ('Erchin', 33),
  ('Temurah', 33),
  ('Kerisos', 27),
  ('Meilah', 21),
  ('Kinnim', 3),
  ('Tamid', 8),
  ('Middos', 4),
  ('Niddah', 72),
];

/// What the cycle calls the masechta on [day], from the calendar itself.
String _cycleDafName(DateTime day) =>
    JewishCalendar.fromDateTime(day).getDafYomiBavli().getMasechtaTransliterated();

/// The same masechta, spelled the way the bundled catalog spells it.
///
/// Nine spellings differ between the calendar library and the catalog
/// (`Beitzah`/`Beitza`, `Megillah`/`Megilla`, `Chagigah`/`Chagiga`,
/// `Kesuvos`/`Kesubos`, `Gittin`/`Gitin`, `Bava Kamma`/`Bava Kama`,
/// `Horayos`/`Horayos`…), which is exactly why the *plan* maps by number and
/// not by name. This map exists only so a test can compare the two lists, and a
/// tenth spelling showing up here is a signal that something upstream changed,
/// not something to add quietly.
String _catalogSpelling(String name) => switch (name) {
      'Beitzah' => 'Beitza',
      'Megillah' => 'Megilla',
      'Chagigah' => 'Chagiga',
      'Kesubos' => 'Kesuvos',
      'Gitin' => 'Gittin',
      'Bava Kamma' => 'Bava Kama',
      'Horiyos' => 'Horayos',
      'Arachin' => 'Erchin',
      'Midos' => 'Middos',
      _ => name,
    };

void main() {
  final catalog = JsonCatalogRepository.parse(
    File('assets/catalog/catalog.json').readAsStringSync(),
  );

  /// The leaves under [id], in the order the app walks them (`sortOrder`).
  List<CatalogNode> leavesUnder(String id) {
    List<CatalogNode> walk(String nodeId) => [
      for (final child in catalog.childrenOf(nodeId))
        if (catalog.childrenOf(child.id).isEmpty)
          child
        else
          ...walk(child.id),
    ];
    return walk(id);
  }

  group('the catalog is the Daf Yomi cycle', () {
    test('every masechta, in the cycle order, with the cycle daf count', () {
      final leaves = leavesUnder('shas');
      expect(
        [for (final n in leaves) (n.name, n.unitCount)],
        _cycle,
        reason:
            'a masechta out of order or a daf count off by one moves every '
            'later daf of the cycle, so the difference is a wrong page number '
            'on a real day rather than a data tidiness issue',
      );
    });

    test('and it sums to 2,711 dapim', () {
      expect(
        leavesUnder('shas').fold<int>(0, (sum, n) => sum + n.unitCount),
        2711,
      );
    });

    test('and the calculator is walking the same list, in the same order', () {
      // **The table above is not the last word: the calculator is.** A Daf Yomi
      // plan does not read a name, it reads kosher_dart's *position* and maps it
      // into the catalog's own order (`DafYomiPlan.unitOf`). So if the package
      // ever reordered its list — an upgrade is all it would take — the catalog
      // would silently name the wrong masechta on a day, and every count here
      // would still be right. This walks one real cycle (2,711 days from
      // Berachos 2 on 2020-01-05) through the same call the app makes and checks
      // the two lists meet, position by position.
      var day = DateTime.utc(2020, 1, 5);
      final seen = <(String, int)>[];
      for (var i = 0; i < 2711; i++) {
        final position = dafYomiBavliOn(day);
        expect(position, isNotNull);
        if (seen.length < position!.masechta) {
          // A new position: name it the way the cycle does, then start counting.
          seen.add((_cycleDafName(day), 0));
        }
        final (name, count) = seen.last;
        expect(position.masechta, seen.length, reason: 'position on $day');
        seen[seen.length - 1] = (name, count + 1);
        day = DateTime.utc(day.year, day.month, day.day + 1);
      }
      expect(seen.length, 40);
      expect(
        [for (final (dafName, count) in seen) (_catalogSpelling(dafName), count)],
        _cycle,
        reason:
            'the cycle the calculator computes and the catalog the plan walks '
            'have to be the same list, in the same order, or a day lands on the '
            'wrong masechta',
      );
    });

    test('the four masechtos sharing one pagination run continue their offsets', () {
      // `Meilah` is 2..22, `Kinnim` 23..25, `Tamid` 26..33, `Middos` 34..37 —
      // one printed run. Restarting each at daf 2 would print a page number no
      // edition has.
      final leaves = leavesUnder('kodshimShas');
      final tail = leaves.sublist(leaves.length - 4);
      expect([for (final n in tail) n.name], [
        'Meilah',
        'Kinnim',
        'Tamid',
        'Middos',
      ]);
      expect([for (final n in tail) n.unitOffset], [2, 23, 26, 34]);
    });
  });
}
