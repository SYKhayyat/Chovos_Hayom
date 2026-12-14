import 'dart:io';

import 'package:chovos_hayom/data/catalog/json_catalog_repository.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:flutter_test/flutter_test.dart';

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
