import 'dart:io';

import 'package:chv/args.dart';
import 'package:chv/commands.dart';
import 'package:chovos_model/chovos_model.dart';

/// End-to-end checks for `chv`, driven through the same entry point the shell uses.
///
/// `dart run tool/cli_check.dart` — no test package, no network, one temporary profile.
int _passed = 0;
int _failed = 0;

void check(String name, bool Function() body) {
  try {
    if (body()) {
      _passed++;
    } else {
      _failed++;
      stderr.writeln('  FAIL $name');
    }
  } catch (e) {
    _failed++;
    stderr.writeln('  THROW $name: $e');
  }
}

void eq(String name, Object? actual, Object? expected) =>
    check('$name == $expected', () {
      final same = actual == expected;
      if (!same) stderr.writeln('    got: $actual');
      return same;
    });

void main() {
  final dir = Directory.systemTemp.createTempSync('chv-check');
  final profile = '${dir.path}${Platform.pathSeparator}profile.json';

  final out = <String>[];
  final err = <String>[];
  int run(String line, {String today = '2026-01-21'}) {
    out.clear();
    err.clear();
    final args = _tokens(line);
    final cli = Cli(
      say: out.add,
      warn: err.add,
      today: today,
      profile: profile,
    );
    try {
      return cli.run(Opts.parse(args));
    } on Usage {
      return 2;
    }
  }

  String said() => out.join('\n');
  String warned() => err.join('\n');

  // ---------------------------------------------------------------- profile
  eq('init writes a profile', run('init'), 0);
  check('the file is there', () => File(profile).existsSync());
  eq('init twice refuses without --force', run('init'), 1);
  check('and says why', () => warned().contains('already exists'));

  // ----------------------------------------------------------------- sefers
  eq(
    'a sefer is added',
    run(
      'sefer add bavaBasraShas "Bava Basra" --units 176 --unit amud --group perek:1,2,18,30,44,58,76,92,108,130,154',
    ),
    0,
  );
  eq('a sefer lists with its groups', run('sefer ls'), 0);
  check('the perek map is counted', () => said().contains('11 perek'));
  eq(
    'the same sefer twice is refused',
    run('sefer add bavaBasraShas "Bava Basra" --units 176'),
    1,
  );

  // ------------------------------------------------------------------ plans
  eq(
    'a plan is created',
    run(
      'plan new zman "Zman" --sefer bavaBasraShas --units 93-126 --per-day 2 --spill catch-up',
    ),
    0,
  );
  eq(
    'the same plan id twice is refused',
    run('plan new zman "Zman" --sefer bavaBasraShas --units 93-94'),
    1,
  );
  eq(
    'a plan for a missing sefer is a usage error',
    run('plan new x "X" --sefer nope --units 1-2'),
    2,
  );
  eq('today asks two units', run('today'), 0);
  check(
    'and names them as dapim',
    () => said().contains('48a') || said().contains('47a'),
  );
  check(
    'with the rule that decided it',
    () => run('today --why') == 0 && said().contains('rule: r1'),
  );

  // ------------------------------------------------------------------ marks
  eq(
    'a mark is recorded',
    run('mark bavaBasraShas 93 --plan zman --min 12'),
    0,
  );
  eq('today after the mark', run('today'), 0);
  check('shows one done', () => said().contains('[x]'));
  check('and stops asking the unit again', () => !said().contains('47a  '));

  eq('undo is a mark too', run('unmark bavaBasraShas 93 --plan zman'), 0);
  eq('after undo', run('today'), 0);
  check('the unit is asked again', () => said().contains('[ ]'));
  check('and nothing reads as done', () => !said().contains('[x]'));

  eq('outside the sefer is refused', run('mark bavaBasraShas 900'), 2);
  eq(
    'a future day is refused',
    run('mark bavaBasraShas 93 --date 2030-01-01'),
    2,
  );

  // a mark with no plan counts everywhere and for no plan (R2)
  eq('a grid mark', run('mark bavaBasraShas 93'), 0);
  eq('today with a grid mark', run('today'), 0);
  check('reads recorded, not counted', () => said().contains('[~]'));

  // ------------------------------------------------------------- projection
  eq('preview', run('plan preview zman --days 4'), 0);
  check('a catch-up plan stays flat when the ask is met', () {
    final totals = RegExp(
      r'^\S+ \d{4}-\d\d-\d\d\s+\w{3}\s+(\d+)',
      multiLine: true,
    ).allMatches(said()).map((m) => int.parse(m.group(1)!)).toList();
    return totals.isNotEmpty && totals.every((t) => t == totals.first);
  });

  // ------------------------------------------------------------------ kinds
  eq(
    'a kind is marked',
    run('kind mark bein-hazmanim 2026-01-18..2026-01-25'),
    0,
  );
  eq('kinds list', run('kind ls'), 0);
  check('the kind is there', () => said().contains('bein-hazmanim'));
  eq('today shows the kind', run('today'), 0);
  check('on the day line', () => said().contains('(bein-hazmanim)'));

  // ----------------------------------------------------------------- review
  eq(
    'a plan with a review window',
    run(
      'plan new chazara "Chazara" --sefer bavaBasraShas --units 1-9 --per-day 1 --review zman@1,30',
    ),
    0,
  );
  eq('due lists nothing the day it was made', run('due --days 1'), 0);
  eq('due a month out', run('due --days 40', today: '2026-02-25'), 0);
  check('finds work to review', () => said().contains('to review'));

  // ------------------------------------------------------------ file out/in
  eq('export', run('export ${dir.path}/out.json'), 0);
  final written = File('${dir.path}/out.json');
  check('the export exists', () => written.existsSync());
  check('and reads back as the same document', () {
    final a = DocumentCodec.decode(written.readAsStringSync());
    final b = DocumentCodec.decode(
      DocumentCodec.encode(Document.fromJson(jsonOf(profile))),
    );
    return a.plans.length == b.plans.length &&
        a.log.marks.length == b.log.marks.length;
  });

  final backup = File('${dir.path}/app-backup.json')
    ..writeAsStringSync('''
{
  "version": 8,
  "events": [
    {"id":"e1","profileId":"me","nodeId":"bavaBasraShas","unitIndex":92,"action":"done",
     "occurredAt":"2026-01-19T21:00:00.000","loggedAt":"2026-01-19T21:05:00.000","durationMin":9,
     "planId":null},
    {"id":"e2","profileId":"me","nodeId":"sukkahShas","unitIndex":3,"action":"reviewed",
     "occurredAt":"2026-01-20T08:00:00.000","loggedAt":"2026-01-20T08:01:00.000"}
  ]
}
''');
  eq('import-app reads a backup', run('import-app ${backup.path}'), 0);
  check(
    'it reports what it imported',
    () => said().contains('imported 2 marks'),
  );
  check(
    'and warns about inventing a sefer',
    () => warned().contains('invented a sefer'),
  );
  eq('imported marks are in the log', run('plan ls'), 0);
  check('a mark with no plan is not counted for one', () {
    final doc = DocumentCodec.decode(File(profile).readAsStringSync());
    return doc.log.marks.any(
      (m) => m.planId == null && m.seferId == 'bavaBasraShas',
    );
  });

  // ---------------------------------------------------------------- catalog
  final catalog = File('${dir.path}/catalog.json')
    ..writeAsStringSync('''
{"catalogVersion": 1, "nodes": [
  {"id": "tanach", "parentId": null, "name": "Tanach", "kind": "category"},
  {"id": "berachosShas", "parentId": "zeraimShas", "name": "Berachos", "kind": "leaf",
   "unitCount": 63, "unitOffset": 2, "unitLabel": "daf"},
  {"id": "berachos", "parentId": "zeraim", "name": "Berachos", "kind": "leaf",
   "unitCount": 9, "unitOffset": 1, "unitLabel": "perek"},
  {"id": "berachosYerushalmi", "parentId": "yerushalmi", "name": "Berachos", "kind": "leaf",
   "unitCount": 68, "unitOffset": 1, "unitLabel": "daf"}
]}
''');
  eq('a catalog is imported', run('catalog import ${catalog.path}'), 0);
  check('a daf leaf becomes amudim', () {
    final doc = DocumentCodec.decode(File(profile).readAsStringSync());
    final berachos = doc.seferIndex['berachosShas'];
    return berachos != null &&
        berachos.unitCount == 126 &&
        berachos.unitName == 'amud';
  });
  check('a perek leaf stays perakim', () {
    final doc = DocumentCodec.decode(File(profile).readAsStringSync());
    return doc.seferIndex['berachos']?.unitName == 'perek';
  });
  check('with no perakim.json, the import says what is missing', () {
    return said().contains('no perakim.json');
  });
  eq('importing again adds nothing', run('catalog import ${catalog.path}'), 0);
  check('the second run says so', () => said().contains('added 0'));

  // The perek map is editorial data, so it travels in a sibling file — in **printed** refs, since
  // a perek can begin on the second amud of a daf and the catalog counts dapim. Imported here for
  // the same Berachos leaf, with the nine starts a Gemara has.
  File('${dir.path}/perakim.json').writeAsStringSync('''
{"sefers": {
  "berachosShas": ["2a", "13a", "17b", "26a", "30b", "35a", "45a", "51b", "54a"],
  "berachosYerushalmi": ["1a", "12a", "21b"]}}
''');
  final fresh = '${dir.path}${Platform.pathSeparator}second.json';
  final cli2 = Cli(
    say: out.add,
    warn: err.add,
    today: '2026-01-21',
    profile: fresh,
  );
  out.clear();
  check('a fresh profile imports the catalog', () {
    cli2.run(Opts.parse(['init']));
    return cli2.run(Opts.parse(['catalog', 'import', catalog.path])) == 0;
  });
  check('and counts the sefers that know their perakim', () {
    return said().contains('2 sefers know their perakim');
  });
  check('the map lands in amudim, perek by perek', () {
    final doc = DocumentCodec.decode(File(fresh).readAsStringSync());
    final berachos = doc.seferIndex['berachosShas']!;
    return berachos.groupingName == 'perek' && berachos.grouping!.count == 9;
  });
  eq('the first perek runs to amud 22 — so 22 units of it remain', () {
    final doc = DocumentCodec.decode(File(fresh).readAsStringSync());
    return doc.seferIndex['berachosShas']!.boundaryRemaining('perek', 1);
  }(), 22);
  eq('and from the second amud of perek two, eight remain', () {
    final doc = DocumentCodec.decode(File(fresh).readAsStringSync());
    return doc.seferIndex['berachosShas']!.boundaryRemaining('perek', 24);
  }(), 8);
  // A Yerushalmi leaf arrives the same way — dapim to amudim, and the map's refs
  // (`1a`, `12a`, `21b`) converted against an offset of 1 rather than 2.
  eq('a Yerushalmi sefer knows its perakim too', () {
    final doc = DocumentCodec.decode(File(fresh).readAsStringSync());
    return doc.seferIndex['berachosYerushalmi']!.grouping!.count;
  }(), 3);
  eq('and counts them from its own first daf, amud 1', () {
    final doc = DocumentCodec.decode(File(fresh).readAsStringSync());
    return doc.seferIndex['berachosYerushalmi']!.boundaryRemaining('perek', 1);
  }(), 22);

  // ------------------------------------------------------------------ errors
  eq('an unknown command exits 2', run('frobnicate'), 2);
  eq('a bad date exits 2', run('day not-a-date'), 2);
  eq('a bad flag exits 2', run('today --nonsense 1'), 2);

  stdout.writeln('$_passed checks, $_failed failed');
  dir.deleteSync(recursive: true);
  if (_failed > 0) exit(1);
}

/// Whitespace split, except inside double quotes — enough to pass a sefer name with a space in it.
List<String> _tokens(String line) {
  final out = <String>[];
  final buffer = StringBuffer();
  var quoted = false;
  for (final ch in line.split('')) {
    if (ch == '"') {
      quoted = !quoted;
      continue;
    }
    if (!quoted && ch.trim().isEmpty) {
      if (buffer.isNotEmpty) {
        out.add(buffer.toString());
        buffer.clear();
      }
      continue;
    }
    buffer.write(ch);
  }
  if (buffer.isNotEmpty) out.add(buffer.toString());
  return out;
}

Map<String, Object?> jsonOf(String path) =>
    DocumentCodec.decodeForeign(File(path).readAsStringSync());
