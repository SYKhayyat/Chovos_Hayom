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
class DocumentCodec {
  static String encode(Document document) =>
      const JsonEncoderPretty().convert(document.toJson());

  static Document decode(String source) =>
      Document.fromJson((const JsonDecoderLoose().convert(source) as Map).cast<String, Object?>());
}

/// Small local JSON helpers, so the package keeps zero dependencies.
class JsonEncoderPretty {
  const JsonEncoderPretty();
  String convert(Object? value) => _encode(value, 0);

  String _encode(Object? v, int depth) {
    final pad = '  ' * depth;
    final inner = '  ' * (depth + 1);
    if (v == null) return 'null';
    if (v is String) return _quote(v);
    if (v is num || v is bool) return '$v';
    if (v is List) {
      if (v.isEmpty) return '[]';
      final items = v.map((e) => '$inner${_encode(e, depth + 1)}').join(',\n');
      return '[\n$items\n$pad]';
    }
    if (v is Map) {
      if (v.isEmpty) return '{}';
      final items = v.entries
          .map((e) => '$inner${_quote('${e.key}')}: ${_encode(e.value, depth + 1)}')
          .join(',\n');
      return '{\n$items\n$pad}';
    }
    throw ArgumentError('not JSON: $v');
  }

  String _quote(String s) => '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
}

class JsonDecoderLoose {
  const JsonDecoderLoose();
  Object? convert(String source) => _JsonReader(source).read();
}

class _JsonReader {
  _JsonReader(this.s);
  final String s;
  int i = 0;

  Object? read() {
    final v = _value();
    _ws();
    if (i != s.length) throw FormatException('trailing data at $i');
    return v;
  }

  Object? _value() {
    _ws();
    if (i >= s.length) throw const FormatException('unexpected end of document');
    final c = s[i];
    if (c == '{') return _object();
    if (c == '[') return _array();
    if (c == '"') return _string();
    if (s.startsWith('true', i)) {
      i += 4;
      return true;
    }
    if (s.startsWith('false', i)) {
      i += 5;
      return false;
    }
    if (s.startsWith('null', i)) {
      i += 4;
      return null;
    }
    return _number();
  }

  Map<String, Object?> _object() {
    i++; // {
    final out = <String, Object?>{};
    _ws();
    if (s[i] == '}') {
      i++;
      return out;
    }
    while (true) {
      _ws();
      final key = _string();
      _ws();
      if (s[i] != ':') throw FormatException('expected : at $i');
      i++;
      out[key] = _value();
      _ws();
      if (s[i] == ',') {
        i++;
        continue;
      }
      if (s[i] == '}') {
        i++;
        return out;
      }
      throw FormatException('expected , or } at $i');
    }
  }

  List<Object?> _array() {
    i++; // [
    final out = <Object?>[];
    _ws();
    if (s[i] == ']') {
      i++;
      return out;
    }
    while (true) {
      out.add(_value());
      _ws();
      if (s[i] == ',') {
        i++;
        continue;
      }
      if (s[i] == ']') {
        i++;
        return out;
      }
      throw FormatException('expected , or ] at $i');
    }
  }

  String _string() {
    if (s[i] != '"') throw FormatException('expected " at $i');
    i++;
    final buf = StringBuffer();
    while (true) {
      if (i >= s.length) throw const FormatException('unterminated string');
      final c = s[i++];
      if (c == '"') return buf.toString();
      if (c == r'\') {
        final e = s[i++];
        switch (e) {
          case 'n':
            buf.write('\n');
          case 't':
            buf.write('\t');
          case 'r':
            buf.write('\r');
          case 'b':
            buf.write('\b');
          case 'f':
            buf.write('\f');
          case '"':
            buf.write('"');
          case r'\':
            buf.write(r'\');
          case 'u':
            final hex = s.substring(i, i + 4);
            i += 4;
            buf.writeCharCode(int.parse(hex, radix: 16));
          default:
            throw FormatException('bad escape \\$e');
        }
      } else {
        buf.write(c);
      }
    }
  }

  num _number() {
    final start = i;
    while (i < s.length && '+-0123456789.eE'.contains(s[i])) {
      i++;
    }
    final raw = s.substring(start, i);
    return raw.contains('.') || raw.contains('e') || raw.contains('E')
        ? double.parse(raw)
        : int.parse(raw);
  }

  void _ws() {
    while (i < s.length && ' \n\r\t'.contains(s[i])) {
      i++;
    }
  }
}
