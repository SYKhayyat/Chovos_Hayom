/// A small flag parser. `package:args` would be another dependency for eighty lines of behaviour, and
/// the CLI's whole job is to be readable in a terminal.
class Opts {
  Opts(this.command, this.rest, this._flags);

  final String command;
  final List<String> rest;
  final Map<String, String> _flags;

  String? operator [](String name) => _flags[name];

  bool has(String name) => _flags.containsKey(name);

  int? integer(String name) {
    final raw = _flags[name];
    if (raw == null) return null;
    final value = int.tryParse(raw);
    if (value == null) throw Usage('--$name needs a whole number, not "$raw"');
    return value;
  }

  List<int> intList(String name, {String split = ','}) {
    final raw = _flags[name];
    if (raw == null) return const [];
    return [
      for (final part in raw.split(split))
        if (part.trim().isNotEmpty)
          int.tryParse(part.trim()) ?? (throw Usage('--$name: "$part" is not a number')),
    ];
  }

  /// Values are always strings; a bare `--flag` reads as true.
  static Opts parse(List<String> argv) {
    if (argv.isEmpty) throw Usage('');
    final command = argv.first;
    if (command.startsWith('-')) throw Usage('expected a command, found "$command"');
    final rest = <String>[];
    final flags = <String, String>{};
    for (var i = 1; i < argv.length; i++) {
      final arg = argv[i];
      if (!arg.startsWith('--')) {
        rest.add(arg);
        continue;
      }
      final body = arg.substring(2);
      final eq = body.indexOf('=');
      if (eq >= 0) {
        flags[body.substring(0, eq)] = body.substring(eq + 1);
        continue;
      }
      final next = i + 1 < argv.length ? argv[i + 1] : null;
      if (next != null && !next.startsWith('--')) {
        flags[body] = next;
        i++;
      } else {
        flags[body] = 'true';
      }
    }
    final unknown = flags.keys.where((k) => !_allowedFlags.contains(k));
    if (unknown.isNotEmpty) throw Usage('unknown option --${unknown.first}');
    return Opts(command, rest, flags);
  }

  static const _allowedFlags = {
    'profile',
    'date',
    'plan',
    'min',
    'note',
    'units',
    'unit',
    'group',
    'name',
    'sefer',
    'per-day',
    'weekday',
    'finish',
    'review',
    'spill',
    'days',
    'why',
    'minutes',
    'force',
    'start',
    'all',
  };
}

class Usage implements Exception {
  const Usage(this.message);
  final String message;

  @override
  String toString() => message;
}
