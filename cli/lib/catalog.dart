import 'package:chovos_model/chovos_model.dart';

/// The app's catalog, read into sefers.
///
/// The catalog is the app's own data (`assets/catalog/catalog.json`): 268 leaves, each with a name, a
/// unit count and what its unit is called. The model wants the same three things plus a primary unit
/// — and for a Bavli leaf the primary unit is the **amud**, which the catalog does not carry, so it
/// is derived as two per daf (`R18`: one truth, many names).
///
/// What this cannot derive is where the perakim begin, in amudim. That is editorial (`L9`) and is left
/// absent rather than guessed: a `UnitMap` invented from an even split would put the wrong perek on
/// the wrong daf, and a user would trust it.
class CatalogImport {
  CatalogImport(this.sefers, {required this.skipped, required this.derived});

  final List<Sefer> sefers;

  /// Leaves the catalog has that are not sefers in this sense (categories, zero counts).
  final int skipped;

  /// Leaves whose primary unit was computed rather than read — the Bavli dapim.
  final int derived;

  static CatalogImport fromJson(Map<String, Object?> catalog) {
    final nodes = catalog['nodes'];
    if (nodes is! List) {
      throw const FormatException('that file has no "nodes" — is it the catalog?');
    }
    final sefers = <Sefer>[];
    var skipped = 0;
    var derived = 0;
    for (final raw in nodes) {
      final node = (raw as Map).cast<String, Object?>();
      final id = node['id'] as String?;
      final name = (node['name'] as String?) ?? id;
      final count = (node['unitCount'] as num?)?.toInt();
      final label = node['unitLabel'] as String?;
      if (id == null || name == null || count == null || count < 1 || label == null) {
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
          sefers.add(Sefer(id: id, name: name, unitName: 'amud', unitCount: count * 2));
          derived++;
        case 'perek':
          sefers.add(Sefer(id: id, name: name, unitName: 'perek', unitCount: count));
        case 'siman':
          sefers.add(Sefer(id: id, name: name, unitName: 'siman', unitCount: count));
        default:
          sefers.add(Sefer(id: id, name: name, unitName: label, unitCount: count));
      }
    }
    return CatalogImport(sefers, skipped: skipped, derived: derived);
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
