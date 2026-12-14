import 'dart:io';

import 'package:chovos_hayom/data/catalog/json_catalog_repository.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:flutter_test/flutter_test.dart';

/// The bundled catalog's Yerushalmi daf counts must be the Vilna edition's.
///
/// They were not. All **39** masechtos disagreed with the edition, and by margins
/// that made a plan over a Yerushalmi sefer meaningless rather than slightly off:
/// Shabbos claimed 141 dapim where the edition has 92, Nedarim 94 against 40, Yoma 51
/// against 42. The catalog's own `source` says it was "ported from legacy
/// TasksSetup.java", and these numbers came across with it.
///
/// **Two sources, and they agree.** The Vilna table of contents in a local Otzaria
/// library gives the last labelled daf of each book, and kosher_dart's Yerushalmi
/// cycle gives the same 39 lengths, position for position (38 exactly, and the one
/// difference is Berachos below). The catalog agreed with neither, which is what made
/// this a data fix rather than a preference. `tool/extract_perakim.py
/// --yerushalmi-counts` re-runs the comparison.
///
/// **One daf is deliberately not rounded.** The Vilna toc's last labelled daf for
/// Berachos is 68 and the Yerushalmi cycle counts 69; the sefer's extent follows the
/// edition, and a cycle that reaches daf 69 of Berachos would need a sefer authored
/// with 69. There is no built-in Yerushalmi plan yet, so nothing is off by one today —
/// and when one is built, this is the number to look at.
const _vilna = <(String, int)>[
  ('Berachos', 68),
  ('Peah', 37),
  ('Demai', 34),
  ('Kilayim', 44),
  ('Shviis', 31),
  ('Terumos', 59),
  ('Maasros', 26),
  ('Maaser Sheni', 33),
  ('Challah', 28),
  ('Orlah', 20),
  ('Bikkurim', 13),
  ('Shabbos', 92),
  ('Eruvin', 65),
  ('Pesachim', 71),
  ('Yoma', 42),
  ('Shekalim', 33),
  ('Sukkah', 26),
  ('Rosh Hashana', 22),
  ('Beitza', 22),
  ('Taanis', 26),
  ('Megillah', 34),
  ('Chagigah', 22),
  ('Moed Katan', 19),
  ('Yevamos', 85),
  ('Sotah', 47),
  ('Kesuvos', 72),
  ('Nedarim', 40),
  ('Nazir', 47),
  ('Gittin', 54),
  ('Kidushin', 48),
  ('Bava Kama', 44),
  ('Bava Metzia', 37),
  ('Bava Basra', 34),
  ('Sanhedrin', 57),
  ('Shevuos', 44),
  ('Avodah Zarah', 37),
  ('Makkos', 9),
  ('Horayos', 19),
  ('Niddah', 13),
];

void main() {
  final catalog = JsonCatalogRepository.parse(
    File('assets/catalog/catalog.json').readAsStringSync(),
  );

  List<CatalogNode> leavesUnder(String id) {
    List<CatalogNode> walk(String nodeId) => [
      for (final child in catalog.childrenOf(nodeId))
        if (catalog.childrenOf(child.id).isEmpty) child else ...walk(child.id),
    ];
    return walk(id);
  }

  test('every Yerushalmi masechta is the Vilna edition, daf for daf', () {
    expect(
      [for (final n in leavesUnder('yerushalmi')) (n.name, n.unitCount)],
      _vilna,
      reason:
          'a Yerushalmi daf count that is not the edition moves every later daf of a '
          'plan over that sefer, and the numbers that were here were wrong by tens',
    );
  });

  test('and every one of them is counted in dapim, not amudim', () {
    expect(
      {for (final n in leavesUnder('yerushalmi')) n.unitLabel},
      {UnitLabel.daf},
      reason:
          'R18 makes the Vilna amud the model\'s primary unit and derives it two '
          'per daf (chv catalog import), so a mix of the two here would be six hundred '
          'units one way and half that the other',
    );
  });

  test('the total is 1,554 dapim — the number both sources give', () {
    expect(
      leavesUnder('yerushalmi').fold<int>(0, (sum, n) => sum + n.unitCount),
      1554,
    );
  });
}
