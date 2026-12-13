import 'dart:convert';

import 'kind.dart';
import 'log.dart';
import 'plan.dart';
import 'unit_scheme.dart';

/// The whole profile as one document — **and this is the backup format**, not a second thing that
/// resembles it.
///
/// The app imports and exports it, the CLI reads and writes it, and the conformance vectors are
/// derived from it. One writer at a time; no live sync (`§6`).
class Document {
  Document({
    this.version = currentVersion,
    KindTable? kinds,
    DayKinds? dayKinds,
    List<Sefer>? sefers,
    List<Plan>? plans,
    Log? log,
  })  : kinds = kinds ?? KindTable(),
        dayKinds = dayKinds ?? const DayKinds(),
        sefers = sefers ?? const [],
        plans = plans ?? const [],
        log = log ?? Log.empty;

  /// Bumped once by the schedule model. A reader accepts the previous version's keys for one release
  /// and then refuses them — never silently dropping them.
  static const int currentVersion = 2;

  final int version;
  final KindTable kinds;
  final DayKinds dayKinds;
  final List<Sefer> sefers;
  final List<Plan> plans;

  /// Named `marks` on the wire, so a reader never has to know the class name.
  final Log log;

  late final PlanIndex planIndex = PlanIndex(plans);
  late final SeferIndex seferIndex = SeferIndex(sefers);

  Map<String, Object?> toJson() => {
        'version': version,
        'kinds': kinds.toJson(),
        'dayKinds': dayKinds.toJson(),
        'sefers': [for (final s in sefers) s.toJson()],
        'plans': [for (final p in plans) p.toJson()],
        'marks': [for (final m in log.marks) m.toJson()],
      };

  factory Document.fromJson(Map<String, Object?> json) {
    for (final legacy in const ['cycles', 'goals']) {
      if (json.containsKey(legacy)) {
        throw FormatException(
          'this document still holds "$legacy"; apply the import mapping (SCHEDULE-MODEL L8) '
          'before loading it, rather than dropping it',
        );
      }
    }
    final version = json['version'] as int? ?? 1;
    if (version > currentVersion) {
      throw FormatException(
        'this document is from a newer build (v$version, this build reads v$currentVersion)',
      );
    }
    return Document(
      version: version,
      kinds: KindTable.fromJson((json['kinds'] as List<Object?>?) ?? const []),
      dayKinds: DayKinds.fromJson((json['dayKinds'] as List<Object?>?) ?? const []),
      sefers: [
        for (final raw in (json['sefers'] as List<Object?>?) ?? const [])
          Sefer.fromJson((raw as Map).cast<String, Object?>()),
      ],
      plans: [
        for (final raw in (json['plans'] as List<Object?>?) ?? const [])
          Plan.fromJson((raw as Map).cast<String, Object?>()),
      ],
      log: Log([
        for (final raw in (json['marks'] as List<Object?>?) ?? const [])
          Mark.fromJson((raw as Map).cast<String, Object?>()),
      ]),
    );
  }
}

/// The document as it is written to disk: same shape, one string.
///
/// `dart:convert` is the SDK, not a dependency — the hand-rolled reader this replaced was a
/// solution to a problem that did not exist, and 150 lines nobody should have to trust.
class DocumentCodec {
  static const JsonEncoder _encoder = JsonEncoder.withIndent('  ');

  static String encode(Document document) => _encoder.convert(document.toJson());

  static Document decode(String source) => Document.fromJson(decodeForeign(source));

  /// A file written by something else — the app's backup, which carries keys this document does not —
  /// read as plain JSON so the caller can map it. Nothing is validated here; that is the caller's job
  /// and the caller is where the lossless-import rule lives.
  static Map<String, Object?> decodeForeign(String source) =>
      (jsonDecode(source) as Map).cast<String, Object?>();
}
