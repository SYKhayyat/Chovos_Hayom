import 'dart:convert';
import 'dart:io';

import 'package:chovos_hayom/data/catalog/json_catalog_repository.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:flutter_test/flutter_test.dart';

/// `assets/catalog/perakim.json` — where each perek begins, in printed references, for
/// both Talmuds.
///
/// `R25` lets a rule ask for "the rest of the perek", which needs one number per perek,
/// and those numbers are editorial (`L9`): an even split would put the wrong perek on
/// the wrong daf and be believed. `tool/extract_perakim.py` reads them out of a local
/// Otzaria library, and this file is what keeps the result honest — the shape, the
/// sefers that are deliberately absent, and one masechta written out in full so a
/// regenerated file cannot quietly drift.
///
/// **The refs are `daf + amud` (`17b`), not daf numbers.** 253 of the 579 perakim
/// begin on the *second* amud of a daf, and the bundled catalog counts dapim — so a
/// daf-space map would move those boundaries an amud early. The amud is the fact; the
/// daf count is the catalog's own simplification.
void main() {
  final catalog = JsonCatalogRepository.parse(
    File('assets/catalog/catalog.json').readAsStringSync(),
  );
  final raw =
      jsonDecode(File('assets/catalog/perakim.json').readAsStringSync())
          as Map<String, Object?>;
  final sefers = (raw['sefers'] as Map).cast<String, Object?>();

  /// Every leaf the maps may speak about, by id: both Talmuds.
  Map<String, CatalogNode> talmudLeaves() {
    final out = <String, CatalogNode>{};
    void walk(String id) {
      for (final child in catalog.childrenOf(id)) {
        if (catalog.childrenOf(child.id).isEmpty) {
          out[child.id] = child;
        } else {
          walk(child.id);
        }
      }
    }

    walk('shas');
    walk('yerushalmi');
    return out;
  }

  test('every map is for a daf leaf of the bundled catalog, and no other', () {
    final leaves = talmudLeaves();
    expect(sefers.keys, everyElement(isIn(leaves.keys)));
    expect(
      {for (final id in sefers.keys) leaves[id]!.unitLabel},
      {UnitLabel.daf},
      reason:
          'a perek map belongs to a sefer counted in dapim; a perek-only sefer '
          'already has perakim as its units',
    );
  });

  test('the five sefers without a map are the five that cannot have one', () {
    // Named rather than counted, because "36 of 40" would hide the reason: three are
    // not Bavli in the library at all (the cycle takes Shekalim from Yerushalmi and
    // Kinnim/Middos from Mishnayos), and Tamid's printed run in the library starts at
    // daf 25 while the catalog starts it at 26, so its perakim do not land in the
    // catalog's own units. Absent is the honest answer; a guessed map is not.
    final missing = talmudLeaves().keys
        .where((id) => !sefers.containsKey(id))
        .toSet();
    // Yerushalmi Shabbos joins them for a different reason: the library's Vilna toc
    // repeats `92a` for its last four perakim, so there is no boundary to read — and a
    // map that claimed four perakim begin on one amud would be a wrong answer in the
    // shape of a right one.
    expect(missing, {
      'shekalimShas',
      'kinnimShas',
      'tamidShas',
      'middosShas',
      'shabbosYerushalmi',
    });
  });

  test(
    'every perek starts inside its sefer, in order, and the first is the first daf',
    () {
      final leaves = talmudLeaves();
      for (final entry in sefers.entries) {
        final leaf = leaves[entry.key]!;
        final refs = (entry.value as List<Object?>).cast<String>();
        final dafs = <int>[];
        final amudim = <String>[];
        for (final ref in refs) {
          expect(
            ref,
            matches(RegExp(r'^\d+[ab]$')),
            reason: '${entry.key}: $ref',
          );
          dafs.add(int.parse(ref.substring(0, ref.length - 1)));
          amudim.add(ref.substring(ref.length - 1));
        }
        final last = leaf.unitOffset + leaf.unitCount - 1;
        expect(
          dafs.first,
          leaf.unitOffset,
          reason: '${entry.key} starts at perek 1',
        );
        expect(dafs.last, lessThanOrEqualTo(last), reason: entry.key);
        expect(dafs, orderedEquals(dafs.toList()..sort()), reason: entry.key);
        expect(
          {
            for (var i = 1; i < dafs.length; i++)
              dafs[i] > dafs[i - 1] || amudim[i] == 'b',
          },
          {true},
          reason: '${entry.key}: a repeated daf has to be the second amud',
        );
      }
    },
  );

  test('Berachos is the nine perakim a Gemara has, at the amudim it has', () {
    // Written out by hand from a printed Berachos, and the one assertion in this file
    // that does not depend on the extractor agreeing with itself.
    expect(sefers['berachosShas'], [
      '2a', // מאימתי
      '13a', // היה קורא
      '17b', // מי שמתו
      '26a', // תפלת השחר
      '30b', // אין עומדין
      '35a', // כיצד מברכין
      '45a', // שלשה שאכלו
      '51b', // אלו דברים
      '54a', // הרואה
    ]);
  });

  test('Berachos Yerushalmi is the nine perakim the Vilna edition has', () {
    // The Yerushalmi is amud-indexed (`R18`): the Vilna edition starts each perek on an
    // amud boundary, and the library's toc lists each `דף`/amud under the perek it falls
    // in — so these are read, not rounded from an even split.
    expect(sefers['berachosYerushalmi'], [
      '1a',
      '12a',
      '21b',
      '29a',
      '36b',
      '41a',
      '51a',
      '56b',
      '62a',
    ]);
  });

  test('579 perakim, 253 of them on a second amud', () {
    // A fingerprint, not a fact about the world: it is here so a regenerated file that
    // loses an amud marker (the extractor's one subtlety) fails loudly rather than
    // making boundaries quietly earlier.
    final all = [
      for (final v in sefers.values) ...(v as List<Object?>).cast<String>(),
    ];
    expect(all.length, 579);
    expect(all.where((ref) => ref.endsWith('b')).length, 253);
  });
}
