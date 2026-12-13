import 'dart:io';

import 'package:chovos_model/chovos_model.dart';

/// Where the profile lives, and the only place it is written.
///
/// One file, one writer, atomic replace. `CHV_PROFILE` points it somewhere else — that is how the
/// conformance run and a curious user both avoid touching a real profile.
class Store {
  Store([String? path]) : path = path ?? defaultPath();

  final String path;

  static String defaultPath() {
    final env = Platform.environment['CHV_PROFILE'];
    if (env != null && env.isNotEmpty) return env;
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return 'profile.json';
    return '$home${Platform.pathSeparator}.chovos-hayom'
        '${Platform.pathSeparator}profile.json';
  }

  bool get exists => File(path).existsSync();

  Document read() {
    final file = File(path);
    if (!file.existsSync()) return Document();
    final raw = file.readAsStringSync();
    if (raw.trim().isEmpty) return Document();
    return DocumentCodec.decode(raw);
  }

  /// Write-then-rename: a crash mid-write leaves the previous profile intact, never a truncated one.
  void write(Document document) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final tmp = File('$path.tmp');
    tmp.writeAsStringSync(DocumentCodec.encode(document));
    tmp.renameSync(path);
  }

  /// The log is append-only, so the next number is simply one past the highest.
  static int nextSeq(Log log) {
    var top = 0;
    for (final m in log.marks) {
      if (m.seq > top) top = m.seq;
    }
    return top + 1;
  }

  /// A mark is appended, never edited: removing the last thing you did is a new mark that says so.
  static Document append(Document doc, Mark mark) => Document(
        version: doc.version,
        kinds: doc.kinds,
        dayKinds: doc.dayKinds,
        sefers: doc.sefers,
        plans: doc.plans,
        log: doc.log.append(mark),
      );

  static Document replace(Document doc, {List<Plan>? plans, List<Sefer>? sefers, KindTable? kinds, DayKinds? dayKinds}) =>
      Document(
        version: doc.version,
        kinds: kinds ?? doc.kinds,
        dayKinds: dayKinds ?? doc.dayKinds,
        sefers: sefers ?? doc.sefers,
        plans: plans ?? doc.plans,
        log: doc.log,
      );
}
