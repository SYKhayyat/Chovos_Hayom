import 'dart:io';

import 'package:chovos_hayom/data/catalog/json_catalog_repository.dart';
import 'package:chovos_hayom/data/catalog/json_perakim_repository.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's view of `assets/catalog/perakim.json`.
///
/// `test/data/perakim_test.dart` checks the *file* — its shape, its four named
/// absences and the 306/273 split. This checks the conversion the app does on the
/// way in, which is the part a plan would read: printed references to unit indices,
/// against each sefer's own offset.
void main() {
  // Reads the real assets from disk (CWD is the package root under `flutter test`).
  final catalog = JsonCatalogRepository.parse(
    File('assets/catalog/catalog.json').readAsStringSync(),
  );
  final maps = JsonPerakimRepository.parse(
    catalog,
    File('assets/catalog/perakim.json').readAsStringSync(),
  );

  group('the conversion from printed references to unit indices', () {
    test('Berachos starts where the sefer starts, on daf 2', () {
      // Shas leaves are numbered from 2 (`unitOffset: 2`), and the map's first ref
      // is `2a` — so unit 1 and daf 2 are the same place, which is the whole
      // conversion.
      final berachos = maps['berachosShas']!;
      expect(berachos.starts.first, 2);
      expect(berachos.node.unitOffset, 2);
      expect(berachos.perakim, 9);
    });

    test("a perek's end is the unit before the next perek's start", () {
      final berachos = maps['berachosShas']!;
      // `2a, 13a, 17b, …` → units 2, 13, 17 — so perek 1 is dapim 2–12.
      expect(berachos.starts.take(3), [2, 13, 17]);
      expect(berachos.endOf(2), 12);
      expect(berachos.endOf(13), 16);
    });

    test('a perek beginning on a second amud is placed on that daf', () {
      // `17b` is perek 3's first amud and daf 17 is the unit. A mark on daf 17 is a
      // mark on the whole daf, whose second amud is that first amud — so the
      // learner is in perek 3, and the boundary belongs at 17 and not at 18.
      final berachos = maps['berachosShas']!;
      expect(berachos.startOf(17), 17);
      expect(berachos.startOf(16), 13);
    });

    test('the last perek runs to the end of the sefer', () {
      // The map lists starts and says nothing about where the last perek stops;
      // the sefer's own count is what knows.
      final berachos = maps['berachosShas']!;
      // Berachos is 63 dapim from daf 2, so its last unit is 64.
      final last = berachos.starts.last;
      expect(berachos.node.unitCount, 63);
      expect(berachos.endOf(last), 64);
      expect(berachos.endOf(64), 64);
    });

    test('the Yerushalmi is numbered from 1, and converts by its own offset', () {
      final yerushalmi = maps['berachosYerushalmi']!;
      expect(yerushalmi.node.unitOffset, 1);
      expect(yerushalmi.starts.first, 1);
      expect(yerushalmi.starts.take(3), [1, 12, 21]);
    });
  });

  group('how much is left in the perek (R25)', () {
    test('counts the unit itself, so the last one asks for 1', () {
      final berachos = maps['berachosShas']!;
      // Perek 3 is dapim 17–25, so the day it starts asks for nine.
      expect(berachos.remainingFrom(17), 9);
      expect(berachos.remainingFrom(25), 1);
    });

    test('and a unit outside the map has no answer at all', () {
      final berachos = maps['berachosShas']!;
      expect(berachos.remainingFrom(1), isNull, reason: 'before daf 2');
      expect(berachos.remainingFrom(65), isNull, reason: 'past the last daf');
    });

    test('every mapped sefer answers inside its own units', () {
      for (final entry in maps.entries) {
        final map = entry.value;
        final first = map.node.unitOffset;
        final last = map.node.unitOffset + map.node.unitCount - 1;
        expect(map.starts.first, first, reason: '${entry.key} starts at its own start');
        expect(map.starts.last, lessThanOrEqualTo(last), reason: entry.key);
        expect(map.remainingFrom(first), greaterThan(0), reason: entry.key);
        expect(
          map.remainingFrom(last),
          greaterThan(0),
          reason: '${entry.key} a sefer must end inside a perek, not past the last one',
        );
      }
    });
  });

  group('what the app refuses', () {
    Catalog withNode({int offset = 2, int count = 63}) => Catalog([
      CatalogNode(
        id: 'sefer',
        parentId: null,
        name: 'Test',
        kind: NodeKind.leaf,
        unitCount: count,
        unitOffset: offset,
      ),
    ]);

    Map<String, PerekMap> parse(String refs) => JsonPerakimRepository.parse(
      withNode(),
      '{"sefers": {"sefer": $refs}}',
    );

    test('a map that does not begin at the sefer begins nowhere', () {
      // `3a` for a sefer numbered from 2 would make perek 1 a fragment and put
      // every later boundary one daf early.
      expect(parse('["3a", "13a"]'), isEmpty);
    });

    test('a map that goes backwards is refused', () {
      expect(parse('["2a", "13a", "9a"]'), isEmpty);
    });

    test('a map that runs past the sefer is refused', () {
      expect(parse('["2a", "70a"]'), isEmpty);
    });

    test('a reference this reader does not understand is refused', () {
      expect(parse('["2a", "perek"]'), isEmpty);
      expect(parse('["2a", ""]'), isEmpty);
      expect(parse('["2a", 12]'), isEmpty);
    });

    test('a map for a sefer the catalog does not have is dropped', () {
      final only = JsonPerakimRepository.parse(
        withNode(),
        '{"sefers": {"gone": ["2a", "13a"]}}',
      );
      expect(only, isEmpty);
    });

    test('and a stupid small file is not a crash', () {
      expect(JsonPerakimRepository.parse(withNode(), '{}'), isEmpty);
      expect(JsonPerakimRepository.parse(withNode(), '[]'), isEmpty);
      expect(JsonPerakimRepository.parse(withNode(), '{"sefers": 3}'), isEmpty);
    });
  });

  group('the bundled data through the app', () {
    test('all 74 mapped sefers convert, and the five absentees stay absent', () {
      expect(maps, hasLength(74));
      for (final missing in [
        'shekalimShas',
        'kinnimShas',
        'tamidShas',
        'middosShas',
        'shabbosYerushalmi',
      ]) {
        expect(maps.containsKey(missing), isFalse, reason: missing);
      }
    });
  });
}
