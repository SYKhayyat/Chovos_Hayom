import '../entities/perek_map.dart';

/// Where each sefer's perakim begin, as shipped data (`F2`).
///
/// One table for the whole app, loaded once, the same shape as
/// [CatalogRepository]: a repository answers *the file*, and a caller looks up the
/// sefer it is about.
///
/// **A sefer absent from the table is a real answer, not a missing one.** Five
/// sefers in the bundled catalog have no map, each for a reason the extractor
/// prints — no base book in the library, a pagination the catalog cannot address,
/// or a table of contents that repeats a daf label. A sefer without a map simply
/// cannot be asked for a perek, which is the honest outcome; a guessed map would
/// be believed.
abstract interface class PerakimRepository {
  /// Every map, keyed by catalog node id. Empty when the data file is missing,
  /// unreadable, or speaks about no sefer this catalog has.
  Future<Map<String, PerekMap>> load();
}
