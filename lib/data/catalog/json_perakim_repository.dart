import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../../core/parse.dart';
import '../../domain/entities/catalog.dart';
import '../../domain/entities/catalog_node.dart';
import '../../domain/entities/perek_map.dart';
import '../../domain/repositories/catalog_repository.dart';
import '../../domain/repositories/perakim_repository.dart';

/// Loads `assets/catalog/perakim.json` and turns it into unit-index maps.
///
/// The file states each perek's start as a **printed reference** — `17b` is daf 17,
/// second amud — and the app numbers its units the same way a daf is printed, so
/// the conversion is "read the number and drop the amud". `2a` is unit 2 and `1a`
/// is unit 1; there is no offset arithmetic, because [CatalogNode.unitOffset] is
/// where the sefer *begins*, not a shift to subtract.
///
/// The amud is read and then dropped deliberately: this app's units are dapim, and
/// a tick on a daf means the whole daf, so the perek that daf falls in is the perek
/// whose first amud is on it ([PerekMap] argues this).
///
/// **A map the catalog cannot address is refused, not bent** — the same rule the
/// extractor applies when it writes the file. A sefer whose refs do not start at its
/// own first unit, do not rise, or run past its own end gets no map, and a sefer
/// with no map cannot be asked for a perek.
class JsonPerakimRepository implements PerakimRepository {
  JsonPerakimRepository({
    required this.catalog,
    this.assetPath = 'assets/catalog/perakim.json',
  });

  final CatalogRepository catalog;
  final String assetPath;

  Map<String, PerekMap>? _cached;

  @override
  Future<Map<String, PerekMap>> load() async =>
      _cached ??= parse(await catalog.load(), await rootBundle.loadString(assetPath));

  /// Turn the file's text into maps against [catalog]. Exposed for testing, the
  /// way [JsonCatalogRepository.parse] is: the refusal rules below are what keep a
  /// stale or hand-edited data file from placing a perek on the wrong daf, and they
  /// are cheaper to check here than through the bundle.
  static Map<String, PerekMap> parse(Catalog catalog, String rawJson) {
    final raw = jsonDecode(rawJson);
    if (raw is! Map) return const {};
    final sefers = raw['sefers'];
    if (sefers is! Map) return const {};

    final out = <String, PerekMap>{};
    for (final entry in sefers.entries) {
      final nodeId = entry.key;
      if (nodeId is! String) continue;
      final node = catalog.byId(nodeId);
      // A map for a sefer the catalog no longer has is not a map this app can
      // place. Skipping it is the difference between a stale data file and a
      // crash on a rename.
      if (node == null) continue;
      final starts = _startsOf(node, entry.value);
      if (starts != null) out[nodeId] = PerekMap(node: node, starts: starts);
    }
    return out;
  }

  /// The map's unit indices, or null when the catalog and the file disagree.
  static List<int>? _startsOf(CatalogNode node, Object? refs) {
    if (refs is! List || refs.isEmpty) return null;
    final last = node.unitOffset + node.unitCount - 1;
    final starts = <int>[];
    for (final ref in refs) {
      final unit = _dafOf(ref);
      if (unit == null) return null;
      if (unit < node.unitOffset || unit > last) return null;
      if (starts.isNotEmpty && unit <= starts.last) return null;
      starts.add(unit);
    }
    // A map that does not begin where the sefer begins would make the first perek
    // a fragment of a perek, and every later boundary would be off by the gap.
    return starts.first == node.unitOffset ? starts : null;
  }

  /// `'17b'` → 17. The trailing amud letter is optional and is not part of the
  /// number; anything else is a reference this reader does not understand.
  static int? _dafOf(Object? ref) {
    if (ref is! String || ref.isEmpty) return null;
    final digits = ref.endsWith('a') || ref.endsWith('b')
        ? ref.substring(0, ref.length - 1)
        : ref;
    return positiveInt(digits);
  }
}
