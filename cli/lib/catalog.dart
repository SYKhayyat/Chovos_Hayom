import 'dart:io';

import 'package:chovos_model/chovos_model.dart';

/// The app's catalog, read into sefers.
///
/// The catalog is the app's own data (`assets/catalog/catalog.json`): 268 leaves, each with a name, a
/// unit count and what its unit is called. The model wants the same three things plus a primary unit
/// — and for a Bavli leaf the primary unit is the **amud**, which the catalog does not carry, so it
/// is derived as two per daf (`R18`: one truth, many names).
///
/// What this cannot derive is where the perakim begin, in amudim. That is editorial (`L9`), so it is
/// **read** from `perakim.json` beside the catalog when that file is there, and left absent rather
/// than guessed when it is not: a `UnitMap` invented from an even split would put the wrong perek on
/// the wrong daf, and a user would trust it. `tool/extract_perakim.py` writes that file from a local
/// Otzaria library, which is where the numbers come from.
class CatalogImport {
  CatalogImport(
    this.sefers, {
    required this.skipped,
    required this.derived,
    this.grouped = 0,
    this.ungrouped = 0,
  });

  final List<Sefer> sefers;

  /// Leaves the catalog has that are not sefers in this sense (categories, zero counts).
  final int skipped;

  /// Leaves whose primary unit was computed rather than read — the Bavli dapim.
  final int derived;

  /// Daf leaves that came with a perek map, and those that did not (no data, or a map the
  /// catalog's daf numbering cannot hold).
  final int grouped;
  final int ungrouped;

  /// The perek map beside a catalog file, or `null` when there is none.
  ///
  /// A sibling file rather than a field in the catalog: the map is in **printed** references
  /// (`17b`), because a perek can begin on the second amud of a daf and the catalog counts dapim
  /// (`F12`). Keeping it separate leaves the catalog a plain unit count.
  static Map<String, List<String>>? loadPerakim(File catalog) {
    final sibling = File(
      '${catalog.parent.path}${Platform.pathSeparator}perakim.json',
    );
    if (!sibling.existsSync()) return null;
    final json = DocumentCodec.decodeForeign(sibling.readAsStringSync());
    final sefers = json['sefers'];
    if (sefers is! Map) return null;
    return {
      for (final entry in sefers.entries)
        '${entry.key}': [
          for (final ref in entry.value as List<Object?>) '$ref',
        ],
    };
  }

  static CatalogImport fromJson(
    Map<String, Object?> catalog, {
    Map<String, List<String>> perakim = const {},
  }) {
    final nodes = catalog['nodes'];
    if (nodes is! List) {
      throw const FormatException(
        'that file has no "nodes" — is it the catalog?',
      );
    }
    final sefers = <Sefer>[];
    var skipped = 0;
    var derived = 0;
    var grouped = 0;
    var ungrouped = 0;
    for (final raw in nodes) {
      final node = (raw as Map).cast<String, Object?>();
      final id = node['id'] as String?;
      final name = (node['name'] as String?) ?? id;
      final count = (node['unitCount'] as num?)?.toInt();
      final label = node['unitLabel'] as String?;
      final offset = (node['unitOffset'] as num?)?.toInt() ?? 1;
      if (id == null ||
          name == null ||
          count == null ||
          count < 1 ||
          label == null) {
        skipped++;
        continue;
      }
      if (node['kind'] == 'category') {
        skipped++;
        continue;
      }
      switch (label) {
        case 'daf':
          // Two amudim per daf, and the pair is the daf's two sides: unit 1 is 1a, unit 2 is 1b.
          //
          // The perek map arrives in printed references (`17b`), so it is converted into that
          // same amud space: `(daf - unitOffset) * 2 + (amud == 'b' ? 2 : 1)`. A map that would
          // not land as a valid `UnitMap` — not starting at 1, not ascending, or past the end —
          // is dropped rather than bent, and counted so the command can say so.
          final starts = _amudStarts(
            perakim[id],
            offset: offset,
            unitCount: count * 2,
          );
          sefers.add(
            Sefer(
              id: id,
              name: name,
              unitName: 'amud',
              unitCount: count * 2,
              groupingName: starts == null ? null : 'perek',
              grouping: starts == null ? null : UnitMap(starts),
            ),
          );
          if (starts == null) {
            ungrouped++;
          } else {
            grouped++;
          }
          derived++;
        case 'perek':
          sefers.add(
            Sefer(id: id, name: name, unitName: 'perek', unitCount: count),
          );
        case 'siman':
          sefers.add(
            Sefer(id: id, name: name, unitName: 'siman', unitCount: count),
          );
        default:
          sefers.add(
            Sefer(id: id, name: name, unitName: label, unitCount: count),
          );
      }
    }
    return CatalogImport(
      sefers,
      skipped: skipped,
      derived: derived,
      grouped: grouped,
      ungrouped: ungrouped,
    );
  }

  /// Printed perek references (`['2a', '13a', '17b']`) as amud indices, or `null` when the map
  /// cannot be one.
  static List<int>? _amudStarts(
    List<String>? refs, {
    required int offset,
    required int unitCount,
  }) {
    if (refs == null || refs.isEmpty) return null;
    final starts = <int>[];
    for (final ref in refs) {
      final amud = ref.endsWith('b') ? 'b' : 'a';
      final daf = int.tryParse(ref.substring(0, ref.length - 1));
      if (daf == null) return null;
      final index = (daf - offset) * 2 + (amud == 'b' ? 2 : 1);
      if (index < 1 || index > unitCount) return null;
      if (starts.isNotEmpty && index <= starts.last) return null;
      starts.add(index);
    }
    if (starts.first != 1) return null;
    return starts;
  }

  /// Ids already in the profile are left alone: a profile may have a sefer the user renamed or resized,
  /// and an import that overwrites it is an import that loses work.
  List<Sefer> mergedInto(Iterable<Sefer> existing) {
    final have = {for (final s in existing) s.id};
    return [
      ...existing,
      for (final sefer in sefers)
        if (!have.contains(sefer.id)) sefer,
    ];
  }
}
