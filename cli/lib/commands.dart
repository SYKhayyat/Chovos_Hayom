import 'dart:io';

import 'package:chovos_model/chovos_model.dart';

import 'args.dart';
import 'catalog.dart';
import 'render.dart';
import 'store.dart';

typedef Say = void Function(String line);

/// The command table. Each command returns an exit code; nothing calls `exit()` except the entry
/// point, so the conformance run drives every command in one process.
class Cli {
  Cli({required this.say, required this.warn, String? today, String? profile})
    : _todayOverride = today,
      _store = Store(profile);

  final Say say;
  final Say warn;
  final String? _todayOverride;
  final Store _store;

  static const Map<String, String> commands = {
    'init': 'chv init                       create a profile',
    'sefer': 'chv sefer add|ls               the books this profile knows',
    'kind':
        'chv kind mark|ls                name a kind of day and mark days with it',
    'plan': 'chv plan new|ls|show|preview    what is asked, and when',
    'today': 'chv today [--why]              the day as the app would show it',
    'day': 'chv day <YYYY-MM-DD> [--why]    any day, past or future',
    'mark': 'chv mark <sefer> <unit>        record one unit',
    'unmark': 'chv unmark <sefer> <unit>      record that one was not done',
    'due': 'chv due [--days N]             what review is owed',
    'next': 'chv next [--minutes N]         what fits in the time you have',
    'export':
        'chv export [file]              write the profile — this is the backup',
    'import-app':
        'chv import-app <backup>        read a backup written by the app',
    'catalog': 'chv catalog import <file>       the app\'s sefarim, as sefers',
  };

  int run(Opts opts) {
    switch (opts.command) {
      case 'init':
        return _init(opts);
      case 'sefer':
        return _sefer(opts);
      case 'kind':
        return _kind(opts);
      case 'plan':
        return _plan(opts);
      case 'today':
        return _day(opts, null);
      case 'day':
        if (opts.rest.isEmpty) throw const Usage('chv day <YYYY-MM-DD>');
        return _day(opts, _parseDay(opts.rest.first));
      case 'mark':
        return _mark(opts, MarkKind.done);
      case 'unmark':
        return _mark(opts, MarkKind.undone);
      case 'due':
        return _due(opts);
      case 'next':
        return _next(opts);
      case 'export':
        return _export(opts);
      case 'import-app':
        return _importApp(opts);
      case 'catalog':
        return _catalog(opts);
      default:
        throw Usage('no such command: ${opts.command}');
    }
  }

  // ---------------------------------------------------------------- profile

  int _init(Opts opts) {
    if (_store.exists && !opts.has('force')) {
      warn('a profile already exists at ${_store.path}; --force replaces it');
      return 1;
    }
    _store.write(Document());
    say('created ${_store.path}');
    return 0;
  }

  Day get today {
    final raw = _todayOverride ?? Platform.environment['CHV_TODAY'];
    if (raw == null || raw.isEmpty) {
      final now = DateTime.now();
      return Day.of(DateTime(now.year, now.month, now.day));
    }
    final parsed = Day.tryParse(raw);
    if (parsed == null) throw Usage('CHV_TODAY is not a date: $raw');
    return parsed;
  }

  // ----------------------------------------------------------------- sefers

  int _sefer(Opts opts) {
    final doc = _store.read();
    final sub = opts.rest.isEmpty ? 'ls' : opts.rest.first;
    switch (sub) {
      case 'ls':
        if (doc.sefers.isEmpty) {
          say(
            'No sefers.  chv sefer add <id> "<name>" --units <n> [--unit amud]',
          );
          return 0;
        }
        for (final sefer in doc.sefers) {
          final group = sefer.grouping == null
              ? ''
              : '  ${sefer.grouping!.count} ${sefer.groupingName ?? 'groups'}';
          say(
            '${sefer.id.padRight(22)} ${sefer.name.padRight(18)} '
            '${sefer.unitCount} ${sefer.unitName}$group',
          );
        }
        return 0;
      case 'add':
        if (opts.rest.length < 3) {
          throw const Usage(
            'chv sefer add <id> "<name>" --units <n> [--unit amud] [--group perek:1,23,45]',
          );
        }
        final id = opts.rest[1];
        final name = opts.rest[2];
        final units = opts.integer('units');
        if (units == null || units <= 0)
          throw const Usage('--units is a positive number of primary units');
        if (doc.sefers.any((s) => s.id == id)) {
          warn('this profile already has a sefer called $id');
          return 1;
        }
        final grouping = opts['group'] == null
            ? null
            : UnitMap(_grouping(opts['group']!));
        final sefer = Sefer(
          id: id,
          name: name,
          unitName: opts['unit'] ?? 'unit',
          unitCount: units,
          groupingName: grouping == null ? null : 'perek',
          grouping: grouping,
        );
        _store.write(Store.replace(doc, sefers: [...doc.sefers, sefer]));
        say(
          'added $id · $name · $units ${sefer.unitName}'
          '${grouping == null ? '' : ' in ${grouping.count} perakim'}',
        );
        return 0;
      default:
        throw Usage('chv sefer add|ls — not "$sub"');
    }
  }

  List<int> _grouping(String raw) {
    final colon = raw.indexOf(':');
    if (colon < 0)
      throw const Usage(
        '--group looks like perek:1,23,45 (the first unit of each)',
      );
    final starts = <int>[];
    for (final piece in raw.substring(colon + 1).split(',')) {
      if (piece.trim().isEmpty) continue;
      final value = int.tryParse(piece.trim());
      if (value == null)
        throw Usage('--group: "${piece.trim()}" is not a number');
      starts.add(value);
    }
    if (starts.isEmpty || starts.first != 1) {
      throw const Usage('--group: the first group starts at unit 1');
    }
    return starts;
  }

  // ------------------------------------------------------------------- kinds

  int _kind(Opts opts) {
    final doc = _store.read();
    final sub = opts.rest.isEmpty ? 'ls' : opts.rest.first;
    switch (sub) {
      case 'ls':
        final days = doc.kinds.ofTarget(KindTarget.day).toList()
          ..sort((a, b) => a.id.compareTo(b.id));
        if (days.isEmpty) {
          say(
            'No day kinds.  chv kind mark bein-hazmanim 2026-01-20..2026-01-26',
          );
          return 0;
        }
        for (final kind in days) {
          final spans = doc.dayKinds.assignments
              .where((a) => a.kindId == kind.id)
              .length;
          say(
            '${kind.id.padRight(20)} ${kind.name.padRight(20)} $spans span${spans == 1 ? '' : 's'}',
          );
        }
        return 0;
      case 'mark':
        if (opts.rest.length < 3)
          throw const Usage('chv kind mark <kind> <from>[..<to>]');
        final name = opts.rest[1];
        final id = _slug(name);
        final (from, to) = _span(opts.rest[2]);
        final known = doc.kinds[id];
        final kinds = known == null
            ? KindTable([
                ...doc.kinds.all,
                Kind(id: id, name: name, target: KindTarget.day),
              ])
            : doc.kinds;
        final dayKinds = doc.dayKinds.plus(
          DayKindAssignment(kindId: id, from: from, to: to),
        );
        _store.write(Store.replace(doc, kinds: kinds, dayKinds: dayKinds));
        final days = to.daysBetween(from) + 1;
        say(
          'marked $days day${days == 1 ? '' : 's'} as $name'
          '${days == 1 ? ' ($from)' : ' ($from to $to)'}',
        );
        return 0;
      default:
        throw Usage('chv kind mark|ls — not "$sub"');
    }
  }

  static List<int> _windows(String raw) {
    final out = <int>[];
    for (final piece in raw.split(',')) {
      if (piece.trim().isEmpty) continue;
      final value = int.tryParse(piece.trim());
      if (value == null || value <= 0) {
        throw Usage(
          '--review windows are days, like --review $_defaultWindows',
        );
      }
      out.add(value);
    }
    if (out.isEmpty) throw const Usage('--review needs at least one window');
    return out;
  }

  static const _defaultWindows = '7,30';

  static String _slug(String name) {
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.isEmpty)
      throw Usage('"$name" has no letters or digits to make an id from');
    return slug;
  }

  (Day, Day) _span(String raw) {
    final dots = raw.indexOf('..');
    if (dots < 0) {
      final day = _parseDay(raw);
      return (day, day);
    }
    final from = _parseDay(raw.substring(0, dots));
    final to = _parseDay(raw.substring(dots + 2));
    if (to < from) throw Usage('$from..$to ends before it starts');
    return (from, to);
  }

  // ------------------------------------------------------------------- plans

  int _plan(Opts opts) {
    final doc = _store.read();
    final sub = opts.rest.isEmpty ? 'ls' : opts.rest.first;
    final render = Render(doc: doc, today: today);
    switch (sub) {
      case 'ls':
        say(render.planList());
        return 0;
      case 'show':
        if (opts.rest.length < 2) throw const Usage('chv plan show <id>');
        final plan = doc.planIndex[opts.rest[1]];
        if (plan == null) throw Usage('no plan called ${opts.rest[1]}');
        say(render.planShow(plan));
        return 0;
      case 'preview':
        if (opts.rest.length < 2)
          throw const Usage('chv plan preview <id> [--days N]');
        final plan = doc.planIndex[opts.rest[1]];
        if (plan == null) throw Usage('no plan called ${opts.rest[1]}');
        say(render.previewOf(plan, days: opts.integer('days')));
        return 0;
      case 'new':
        return _planNew(doc, opts);
      default:
        throw Usage('chv plan new|ls|show|preview — not "$sub"');
    }
  }

  int _planNew(Document doc, Opts opts) {
    if (opts.rest.length < 3) {
      throw const Usage(
        'chv plan new <id> "<name>" --sefer <sefer> --units 1-126 [--per-day 2] [--finish 2026-06-30]',
      );
    }
    final id = opts.rest[1];
    final name = opts.rest[2];
    if (doc.planIndex[id] != null) {
      warn('this profile already has a plan called $id');
      return 1;
    }
    final seferId = opts['sefer'];
    if (seferId == null)
      throw const Usage('--sefer names the book this plan is for');
    final sefer = doc.seferIndex[seferId];
    if (sefer == null)
      throw Usage('no sefer called $seferId — chv sefer add it first');

    final span = opts['units'] ?? 'all';
    var start = opts.integer('start') ?? 1;
    int? end;
    if (span != 'all') {
      final dash = span.indexOf('-');
      if (dash < 0) {
        end = int.tryParse(span);
        if (end == null) throw Usage('--units is 1-126, a single unit, or all');
      } else {
        start = int.tryParse(span.substring(0, dash)) ?? start;
        end = int.tryParse(span.substring(dash + 1));
        if (end == null)
          throw const Usage('--units is 1-126, a single unit, or all');
      }
    }
    if (start < 1) throw const Usage('units start at 1');
    if (end != null && end < start)
      throw Usage('--units $start-$end ends before it starts');
    if (end != null && end > sefer.unitCount) {
      warn(
        '$seferId has ${sefer.unitCount} ${sefer.unitName}; asking up to $end clamps at the end',
      );
      end = sefer.unitCount;
    }

    final perDay = opts.integer('per-day') ?? 1;
    if (perDay < 0) throw const Usage('--per-day cannot be negative');
    final weekdays = opts.intList('weekday');
    for (final w in weekdays) {
      if (w < 0 || w > 6)
        throw Usage('--weekday takes 0 (Sunday) to 6 (Saturday), not $w');
    }

    final items = <Item>[
      Item(
        id: 'i1',
        scope: NodeScope(seferId: seferId, startUnit: start, endUnit: end),
      ),
    ];
    final rows = <Row>[
      Row(
        id: 'r1',
        itemId: 'i1',
        when: const AnyDay(),
        op: RowOp.set,
        // Restricting to weekdays is stated as "the other days are zero", because a rule says what
        // is asked, and a day that asks nothing is a number, not an absence (R4).
        amount: CountAmount(weekdays.isEmpty ? perDay : 0),
        from: today,
      ),
    ];
    for (final weekday in weekdays) {
      rows.add(
        Row(
          id: 'r1d$weekday',
          itemId: 'i1',
          when: OnWeekday(weekday),
          op: RowOp.set,
          amount: CountAmount(perDay),
          from: today,
        ),
      );
    }

    final target = opts['finish'];

    final spill = switch (opts['spill'] ?? 'ignore') {
      'ignore' => Spillover.ignore,
      'catch-up' || 'catchup' => Spillover.catchUp,
      'slide' => Spillover.slide,
      final other => throw Usage(
        '--spill is ignore, catch-up or slide — not "$other"',
      ),
    };

    final reviewOf = opts['review'];
    if (reviewOf != null) {
      final at = reviewOf.indexOf('@');
      final ofPlanId = at < 0 ? id : reviewOf.substring(0, at);
      final written = at < 0
          ? const [7, 30]
          : _windows(reviewOf.substring(at + 1));
      items.add(
        Item(
          id: 'i2',
          scope: ReviewScope(ofPlanId: ofPlanId, windows: written),
        ),
      );
      // A review asks what its rows say runs; the amount comes from the set (R21), so no amount here.
      rows.add(
        Row(
          id: 'r2',
          itemId: 'i2',
          when: const AnyDay(),
          op: RowOp.set,
          from: today,
        ),
      );
    }

    final plan = Plan(
      id: id,
      name: name,
      items: items,
      rows: rows,
      pacing: target == null ? null : FinishBy(_parseDay(target)),
      spillover: spill,
    );
    _store.write(Store.replace(doc, plans: [...doc.plans, plan]));
    say(
      'created $id · $name · i1 ${sefer.name} '
      '${end == null ? 'from $start' : '$start–$end'} · '
      '${weekdays.isEmpty ? '$perDay a day' : '$perDay on ${weekdays.join(', ')}'}'
      '${target == null ? '' : ' · by $target'}',
    );
    return 0;
  }

  // -------------------------------------------------------------------- days

  int _day(Opts opts, Day? day) {
    final doc = _store.read();
    final render = Render(doc: doc, today: today);
    say(render.day(day ?? today, why: opts.has('why')));
    return 0;
  }

  // ------------------------------------------------------------------- marks

  int _mark(Opts opts, MarkKind kind) {
    if (opts.rest.length < 2) {
      throw const Usage(
        'chv mark <sefer> <unit> [--plan <id>] [--date YYYY-MM-DD] [--min N] [--note "..."]',
      );
    }
    final seferId = opts.rest[0];
    final unit = int.tryParse(opts.rest[1]);
    if (unit == null) throw Usage('"${opts.rest[1]}" is not a unit number');
    final doc = _store.read();
    final sefer = doc.seferIndex[seferId];
    if (sefer == null)
      throw Usage('no sefer called $seferId — chv sefer add it first');
    if (unit < 1 || unit > sefer.unitCount) {
      throw Usage('$seferId runs 1..${sefer.unitCount}; $unit is outside it');
    }
    final planId = opts['plan'];
    if (planId != null && doc.planIndex[planId] == null) {
      throw Usage('no plan called $planId');
    }
    final day = opts['date'] == null ? today : _parseDay(opts['date']!);
    if (day > today) throw Usage('$day has not happened yet');
    final mark = Mark(
      id: 'm${Store.nextSeq(doc.log)}',
      seq: Store.nextSeq(doc.log),
      seferId: seferId,
      unit: unit,
      day: day,
      kind: kind,
      planId: planId,
      durationMin: opts.integer('min'),
      haara: opts['note'],
      loggedAt: DateTime.now(),
    );
    _store.write(Store.append(doc, mark));
    final verb = switch (kind) {
      MarkKind.done => 'marked done',
      MarkKind.undone => 'marked not done',
      MarkKind.reviewed => 'marked reviewed',
    };
    say(
      '$verb: $seferId $unit on $day${planId == null ? ' (no plan)' : ' for $planId'}',
    );
    return 0;
  }

  // -------------------------------------------------------------- what is due

  int _due(Opts opts) {
    final days = opts.integer('days') ?? 7;
    if (days < 0) throw const Usage('--days cannot be negative');
    final doc = _store.read();
    say(Render(doc: doc, today: today).due(days: days));
    return 0;
  }

  int _next(Opts opts) {
    final minutes = opts.integer('minutes') ?? 40;
    if (minutes <= 0) throw const Usage('--minutes must be positive');
    final doc = _store.read();
    say(Render(doc: doc, today: today).next(minutes: minutes));
    return 0;
  }

  // ------------------------------------------------------------ file in, file out

  int _export(Opts opts) {
    final doc = _store.read();
    final path = opts.rest.isNotEmpty ? opts.rest[0] : 'chovos-$today.json';
    File(path).writeAsStringSync(DocumentCodec.encode(doc));
    say(
      'wrote $path  (${doc.plans.length} plans, ${doc.log.marks.length} marks)',
    );
    return 0;
  }

  int _importApp(Opts opts) {
    if (opts.rest.isEmpty)
      throw const Usage('chv import-app <backup.json> [--unit daf]');
    final file = File(opts.rest[0]);
    if (!file.existsSync()) throw Usage('no file at ${opts.rest[0]}');
    final json = DocumentCodec.decodeForeign(file.readAsStringSync());
    final events = json['events'];
    if (events is! List)
      throw const Usage(
        'that file has no "events" — is it a Chovos Hayom backup?',
      );

    final doc = _store.read();
    final sefers = [...doc.sefers];
    final byId = {for (final s in sefers) s.id: s};
    var imported = 0;
    var skipped = 0;
    var seq = Store.nextSeq(doc.log);
    final marks = <Mark>[];
    for (final raw in events) {
      final event = (raw as Map).cast<String, Object?>();
      final seferId = event['nodeId'] as String?;
      final unit = (event['unitIndex'] as num?)?.toInt();
      final at = event['occurredAt'] as String?;
      final action = event['action'] as String?;
      if (seferId == null || unit == null || at == null || action == null) {
        skipped++;
        continue;
      }
      byId.putIfAbsent(seferId, () {
        final created = Sefer(
          id: seferId,
          name: seferId,
          unitName: opts['unit'] ?? 'unit',
          unitCount: unit + 1,
        );
        sefers.add(created);
        warn(
          'invented a sefer for $seferId with ${created.unitCount} ${created.unitName}; '
          'set its real size with chv sefer add once it is removed',
        );
        return created;
      });
      final existing = byId[seferId]!;
      if (unit + 1 > existing.unitCount) {
        final grown = Sefer(
          id: existing.id,
          name: existing.name,
          unitName: existing.unitName,
          unitCount: unit + 1,
          groupingName: existing.groupingName,
          grouping: existing.grouping,
        );
        sefers[sefers.indexWhere((s) => s.id == seferId)] = grown;
        byId[seferId] = grown;
      }
      final kind = switch (action) {
        'done' => MarkKind.done,
        'undone' => MarkKind.undone,
        'reviewed' => MarkKind.reviewed,
        _ => null,
      };
      if (kind == null) {
        skipped++;
        continue;
      }
      final when = DateTime.parse(at);
      marks.add(
        Mark(
          id: (event['id'] as String?) ?? 'imported-$seq',
          seq: seq,
          seferId: seferId,
          unit: unit,
          day: Day.of(DateTime(when.year, when.month, when.day)),
          kind: kind,
          planId: event['planId'] as String?,
          durationMin: (event['durationMin'] as num?)?.toInt(),
          haara: event['note'] as String?,
          loggedAt: DateTime.tryParse('${event['loggedAt']}'),
        ),
      );
      seq++;
      imported++;
    }

    final log = Log([...doc.log.marks, ...marks]);
    _store.write(
      Document(
        version: Document.currentVersion,
        kinds: doc.kinds,
        dayKinds: doc.dayKinds,
        sefers: sefers,
        plans: doc.plans,
        log: log,
      ),
    );
    say('imported $imported marks${skipped == 0 ? '' : ', skipped $skipped'}');
    final plans = marks.map((m) => m.planId).whereType<String>().toSet();
    if (plans.isNotEmpty) {
      warn(
        'those marks came from plans this profile does not have (${plans.join(', ')}). '
        'They count as done everywhere and for no plan, which is what R2 says a foreign mark is.',
      );
    }
    return 0;
  }

  int _catalog(Opts opts) {
    if (opts.rest.length < 2 || opts.rest.first != 'import') {
      throw const Usage('chv catalog import <catalog.json>');
    }
    final file = File(opts.rest[1]);
    if (!file.existsSync()) throw Usage('no file at ${opts.rest[1]}');
    final perakim = CatalogImport.loadPerakim(file);
    final imported = CatalogImport.fromJson(
      DocumentCodec.decodeForeign(file.readAsStringSync()),
      perakim: perakim ?? const {},
    );
    final doc = _store.read();
    final merged = imported.mergedInto(doc.sefers);
    _store.write(Store.replace(doc, sefers: merged));
    final added = merged.length - doc.sefers.length;
    say(
      'read ${imported.sefers.length} sefers — ${imported.derived} with amudim derived from dapim, '
      '${imported.skipped} nodes that are not sefers',
    );
    // "A perek a day" needs to know where each perek begins, and that is editorial data rather
    // than something the catalog can be asked for. Saying how many sefers have it — and that some
    // do not — is the difference between a missing feature and a missing file.
    say(
      perakim == null
          ? 'no perakim.json beside the catalog — no sefer can be asked for "a perek a day"'
          : '${imported.grouped} sefers know their perakim, ${imported.ungrouped} do not',
    );
    say(
      'added $added, left ${imported.sefers.length - added} already in the profile untouched',
    );
    return 0;
  }

  Day _parseDay(String raw) {
    final parsed = Day.tryParse(raw);
    if (parsed == null)
      throw Usage('"$raw" is not a date — write it as YYYY-MM-DD');
    return parsed;
  }
}
