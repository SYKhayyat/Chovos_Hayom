// The conformance vectors, replayed.
//
// `test/conformance/*.json` is the artefact a **port** is judged by: a document, and a list of
// questions with the answers the rulings in docs/SCHEDULE-MODEL.md promise. `tool/self_check.dart`
// folds this in, so the vectors cannot rot into files nobody runs.
//
// The format is deliberately small — five ops, each one a function this package already exposes. A
// port implements the document and those five, and it has the model:
//
//   ask           {plan, item, day, withSpillover?}    -> {units} | {none: <reason prefix>}
//   ledger        {plan, day}                          -> {totalAsked, rows: ["<sefer>:<unit> <state>"]}
//   standing      {plan, asOf}                         -> {doneUnits, totalUnits, activeDays, unitDays,
//                                                          askedPerDay, ratePerDay, projectedFinish}
//   isDone        {sefer, unit}                        -> {done}
//   isDoneFor     {plan, sefer, unit}                  -> {done}
//   firstUndoneFor{plan, sefer, start, end, asOf}      -> {unit}
//
// A case may also carry `"why"`, which is printed when it fails.
import 'dart:convert';
import 'dart:io';

import 'package:chovos_model/chovos_model.dart';

/// Every vector file, replayed. Returns the counts so a caller can fold them into its own totals.
({int checks, int failures}) replayConformance({bool verbose = false}) {
  final dir = Directory('test/conformance');
  if (!dir.existsSync()) return (checks: 0, failures: 0);
  final files =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  var checks = 0;
  var failures = 0;
  for (final file in files) {
    final vector = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    final name = vector['name'] as String? ?? file.uri.pathSegments.last;
    if (verbose) stdout.writeln('\n# $name');
    final doc = Document.fromJson(
      (vector['doc'] as Map).cast<String, Object?>(),
    );

    for (final raw in (vector['cases'] as List<Object?>)) {
      final c = (raw as Map).cast<String, Object?>();
      final label = '${c['name']}';
      checks++;
      try {
        final actual = _run(doc, c);
        final expected = (c['expect'] as Map).cast<String, Object?>();
        final bad = _diff(expected, actual);
        if (bad == null) {
          if (verbose) stdout.writeln('  ok   $label');
        } else {
          failures++;
          stderr.writeln('  FAIL $label\n        $bad');
          if (c['why'] != null) stderr.writeln('        why: ${c['why']}');
        }
      } on Object catch (e) {
        failures++;
        stderr.writeln('  THROW $label\n        $e');
      }
    }
  }
  return (checks: checks, failures: failures);
}

Day _day(Object? raw) => Day.parse(raw as String);

Map<String, Object?> _run(Document doc, Map<String, Object?> c) {
  final sefers = doc.seferIndex;
  final plans = doc.planIndex;
  switch (c['op']) {
    case 'ask':
      final plan = plans[c['plan'] as String]!;
      final item = plan.items.firstWhere((i) => i.id == c['item']);
      final ask = askFor(
        plan: plan,
        item: item,
        day: _day(c['day']),
        kinds: doc.dayKinds,
        log: doc.log,
        sefers: sefers,
        plans: plans,
        withSpillover: c['withSpillover'] as bool? ?? true,
      );
      return switch (ask) {
        AskCount(:final units) => {'units': units},
        AskNone(:final reason) => {'none': reason},
      };

    case 'ledger':
      final plan = plans[c['plan'] as String]!;
      final ledger = DayLedger.build(
        plan: plan,
        day: _day(c['day']),
        kinds: doc.dayKinds,
        log: doc.log,
        sefers: sefers,
        plans: plans,
      );
      return {
        'totalAsked': ledger.totalAsked,
        'rows': [
          for (final item in ledger.items)
            for (final row in item.rows)
              '${row.seferId}:${row.unit} ${row.state.name}',
        ],
      };

    case 'standing':
      final plan = plans[c['plan'] as String]!;
      final s = standingFor(
        plan: plan,
        log: doc.log,
        sefers: sefers,
        kinds: doc.dayKinds,
        asOf: _day(c['asOf']),
      );
      return {
        'doneUnits': s.doneUnits,
        'totalUnits': s.totalUnits,
        'activeDays': s.activeDays,
        'unitDays': s.unitDays,
        'askedPerDay': s.askedPerDay,
        'ratePerDay': s.ratePerDay,
        'projectedFinish': s.projectedFinish?.toString(),
      };

    case 'isDone':
      return {'done': doc.log.isDone(c['sefer'] as String, c['unit'] as int)};

    case 'isDoneFor':
      return {
        'done': doc.log.isDoneFor(
          c['plan'] as String,
          c['sefer'] as String,
          c['unit'] as int,
        ),
      };

    case 'firstUndoneFor':
      return {
        'unit': doc.log.firstUndoneFor(
          c['plan'] as String,
          c['sefer'] as String,
          c['start'] as int,
          c['end'] as int,
          asOf: c['asOf'] == null ? null : _day(c['asOf']),
        ),
      };

    default:
      throw FormatException('unknown conformance op: ${c['op']}');
  }
}

/// `null` when [expected] and [actual] agree, else a line naming the first disagreement.
String? _diff(Map<String, Object?> expected, Map<String, Object?> actual) {
  for (final e in expected.entries) {
    final got = actual[e.key];
    if (e.key == 'none') {
      if (got is! String || !got.startsWith(e.value as String)) {
        return '${e.key}: expected a reason starting "${e.value}", got $got';
      }
      continue;
    }
    if (e.key == 'rows') {
      final want = (e.value as List<Object?>).cast<String>();
      final have = got is List ? got.cast<String>() : const <String>[];
      if (want.join('|') != have.join('|')) {
        return 'rows:\n          expected $want\n          got      $have';
      }
      continue;
    }
    if (got is num && e.value is num) {
      if ((got.toDouble() - (e.value as num).toDouble()).abs() > 1e-9) {
        return '${e.key}: expected ${e.value}, got $got';
      }
      continue;
    }
    if (got != e.value) return '${e.key}: expected ${e.value}, got $got';
  }
  return null;
}

void main() {
  final r = replayConformance(verbose: true);
  stdout.writeln('\n${r.checks} conformance checks, ${r.failures} failed');
  if (r.failures != 0) exit(1);
}
