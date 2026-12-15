import 'package:chovos_model/chovos_model.dart';

/// Everything the terminal shows. Kept apart from the commands so a check can compare text without
/// running a shell.
class Render {
  Render({required this.doc, required this.today});

  final Document doc;
  final Day today;

  PlanIndex get plans => doc.planIndex;
  SeferIndex get sefers => doc.seferIndex;

  String kindNames(Day day) {
    final ids = doc.dayKinds.of(day);
    if (ids.isEmpty) return '';
    return ids.map((id) => doc.kinds[id]?.name ?? id).join(', ');
  }

  String dayLine(Day day) => '${day.toString()}  ${_weekday(day)}${_paren(kindNames(day))}';

  static String _paren(String s) => s.isEmpty ? '' : '  ($s)';

  static const _weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  static String _weekday(Day day) => _weekdays[(day.weekday + 0) % 7];

  LedgerOrHealth ledger(Plan plan, Day day) {
    final health = healthOf(
      plan: plan,
      from: day,
      log: doc.log,
      kinds: doc.dayKinds,
      sefers: sefers,
      plans: plans,
      days: 1,
    );
    if (health != PlanHealth.fine) return LedgerOrHealth(null, health);
    return LedgerOrHealth(
      DayLedger.build(
        plan: plan,
        day: day,
        kinds: doc.dayKinds,
        log: doc.log,
        sefers: sefers,
        plans: plans,
      ),
      PlanHealth.fine,
    );
  }

  /// The day as the app would show it: one block per plan, one line per item, each row with its state
  /// and — when asked — the rule that produced the number.
  String day(Day day, {bool why = false}) {
    final buffer = StringBuffer()..writeln(dayLine(day));
    if (doc.plans.isEmpty) {
      buffer.writeln('No plans yet.  chv plan new <id> "<name>" --sefer <sefer> --units 1-<n>');
      return buffer.toString().trimRight();
    }
    var total = 0;
    var done = 0;
    for (final plan in doc.plans) {
      final got = ledger(plan, day);
      switch (got.health) {
        case PlanHealth.coversNothing:
          buffer.writeln('\n${plan.name} · ${plan.id}');
          buffer.writeln('  covers nothing — an item names a sefer this profile does not have.');
          continue;
        case PlanHealth.asksNothing:
          buffer.writeln('\n${plan.name} · ${plan.id}');
          buffer.writeln('  asks nothing today.');
          continue;
        case PlanHealth.fine:
          break;
      }
      final l = got.ledger!;
      buffer.writeln('\n${plan.name} · ${plan.id}');
      for (final item in l.items) {
        final name = _itemName(item.itemId, plan);
        final ask = item.ask;
        if (ask is AskNone) {
          if (ask.reason.isNotEmpty) buffer.writeln('  $name — ${ask.reason}');
          continue;
        }
        final count = (ask as AskCount).units;
        if (count == 0 && item.rows.isEmpty) {
          buffer.writeln('  $name — nothing due');
          continue;
        }
        final units = item.rows.map((r) => _unitLabel(r.seferId, r.unit)).join(' ');
        buffer.writeln('  $name  $count  $units');
        for (final row in item.rows) {
          final mark = switch (row.state) {
            LedgerState.doneHere => '[x]',
            LedgerState.doneElsewhere => '[-]',
            LedgerState.recordedNotCounted => '[~]',
            LedgerState.notDone => '[ ]',
          };
          buffer.writeln('      $mark ${_unitLabel(row.seferId, row.unit)}');
        }
        if (why && ask.byRow != null) {
          buffer.writeln('      rule: ${ask.byRow}${ask.addedBy.isEmpty ? '' : ' + ${ask.addedBy.join(' + ')}'}');
        }
        total += count;
        done += item.rows.where((r) => r.state == LedgerState.doneHere).length;
      }
    }
    buffer.writeln('\n$done of $total done.');
    return buffer.toString().trimRight();
  }

  String _itemName(String itemId, Plan plan) {
    final item = plan.itemById(itemId);
    final scope = item?.scope;
    if (scope is NodeScope) {
      final sefer = sefers[scope.seferId];
      final end = scope.endUnit;
      final span = end == null
          ? 'from ${_unitLabel(scope.seferId, scope.startUnit)}'
          : '${_unitLabel(scope.seferId, scope.startUnit)}–${_unitLabel(scope.seferId, end)}';
      return sefer == null ? '${scope.seferId} $span' : '${sefer.name} $span';
    }
    if (scope is ReviewScope) return 'review of ${scope.ofPlanId}';
    if (scope is CycleScope) return '${scope.cycleId} cycle';
    return itemId;
  }

  /// The primary unit is what the log stores; a person reading a Bavli wants dapim (`R18`).
  String _unitLabel(String seferId, int unit) {
    final sefer = sefers[seferId];
    if (sefer == null) return '$seferId $unit';
    if (sefer.unitName == 'amud') {
      final daf = sefer.dafOf(unit);
      final half = sefer.primaryRangeOfDaf(daf).$1 == unit ? 'a' : 'b';
      return '$daf$half';
    }
    if (sefer.unitName == 'daf') return '${sefer.dafOf(unit)}';
    return '${sefer.unitName} $unit';
  }

  String planList() {
    if (doc.plans.isEmpty) return 'No plans.';
    final buffer = StringBuffer();
    for (final plan in doc.plans) {
      final standing = standingFor(
        plan: plan,
        log: doc.log,
        sefers: sefers,
        kinds: doc.dayKinds,
        asOf: today,
      );
      final target = plan.pacing;
      final parts = <String>[
        '${plan.items.length} item${plan.items.length == 1 ? '' : 's'}',
        '${plan.rows.length} rule${plan.rows.length == 1 ? '' : 's'}',
        if (target is FinishBy) 'by ${target.day}',
        'spill ${plan.spillover.name}',
      ];
      final fraction = standing.fraction;
      final progress = fraction == null ? '' : '  ${(fraction * 100).round()}%';
      buffer.writeln('${plan.id.padRight(16)} ${plan.name}$progress');
      buffer.writeln('${' ' * 17}${parts.join(' · ')}');
    }
    return buffer.toString().trimRight();
  }

  String planShow(Plan plan) {
    final buffer = StringBuffer()
      ..writeln('${plan.name} · ${plan.id}')
      ..writeln('spillover: ${plan.spillover.name}');
    final pacing = plan.pacing;
    if (pacing is FinishBy) buffer.writeln('target: finish by ${pacing.day}');
    if (pacing is AmountPerDay) buffer.writeln('target: ${pacing.units} a day');

    buffer.writeln('\nitems');
    for (final item in plan.items) {
      final scope = item.scope;
      final where = switch (scope) {
        NodeScope(:final seferId, :final startUnit, :final endUnit, :final wraps) =>
          '${sefers[seferId]?.name ?? seferId} '
              '${endUnit == null ? 'from $startUnit' : '$startUnit–$endUnit'}${wraps ? ' (wraps)' : ''}',
        ReviewScope(:final ofPlanId, :final windows) => 'review of $ofPlanId every ${windows.join('/')} days',
        CycleScope(:final cycleId) => 'cycle $cycleId',
      };
      buffer.writeln('  ${item.id.padRight(6)} $where');
    }

    buffer.writeln('\nrules  (narrower fact wins: date > range > weekday > day type > any)');
    for (final row in plan.rows) {
      final end = row.to == null ? '' : ' to ${row.to}';
      final amount = switch (row.amount) {
        null => '—',
        CountAmount(:final units) => '$units',
        BoundaryAmount(:final boundary) => '$boundary',
      };
      final flag = row.adjustment ? '  (one day)' : '';
      buffer.writeln(
        '  ${row.itemId.padRight(6)} ${_when(row.when).padRight(22)} '
        '${amount.padLeft(3)} ${row.op.name.padRight(3)} from ${row.from}$end$flag',
      );
    }
    return buffer.toString().trimRight();
  }

  static String _when(When when) => switch (when) {
        OnDate(:final day) => 'on $day',
        OnRange(:final from, :final to) => '$from..$to',
        OnWeekday(:final weekday) => _weekdays[weekday % 7],
        OnDayKind(:final kindId) => 'day kind $kindId',
        OnDayOfMonth(:final dayOfMonth) => 'the ${_ordinal(dayOfMonth)} of the month',
        OnHebrewDay(:final day, :final month) =>
          month == null ? 'Hebrew day $day' : 'Hebrew $day/$month',
        AnyDay() => 'any day',
      };

  /// "1st", "2nd", "3rd", "15th" — the CLI reads a rule back to a person.
  static String _ordinal(int n) {
    if (n >= 11 && n <= 13) return '${n}th';
    return switch (n % 10) {
      1 => '${n}st',
      2 => '${n}nd',
      3 => '${n}rd',
      _ => '${n}th',
    };
  }

  String previewOf(Plan plan, {int? days}) {
    final p = preview(
      plan: plan,
      from: today,
      log: doc.log,
      kinds: doc.dayKinds,
      sefers: sefers,
      plans: plans,
      cap: days ?? 400,
    );
    final buffer = StringBuffer()
      ..writeln('${plan.name} · ${plan.id}  (${p.allExact ? 'exact' : 'projected'})');
    for (final day in p.days) {
      final flag = day.exact ? ' ' : '~';
      final kinds = kindNames(day.day);
      buffer.writeln(
        '$flag ${day.day}  ${_weekday(day.day)}  ${day.total.toString().padLeft(3)}'
        '${kinds.isEmpty ? '' : '  ($kinds)'}',
      );
    }
    if (p.truncated) buffer.writeln('… cut at ${p.days.length} days');
    return buffer.toString().trimRight();
  }

  String due({int days = 7}) {
    final buffer = StringBuffer();
    final seen = <String>{};
    for (final plan in doc.plans) {
      final windows = <int>{};
      for (final item in plan.items) {
        final scope = item.scope;
        if (scope is ReviewScope) windows.addAll(scope.windows);
      }
      if (windows.isEmpty) continue;
      final sorted = windows.toList()..sort();
      for (var i = 0; i <= days; i++) {
        final day = today.addDays(i);
        final refs = reviewDue(ofPlanId: plan.id, log: doc.log, day: day, windows: sorted);
        if (refs.isEmpty) continue;
        seen.add(plan.id);
        buffer.writeln('$day  ${plan.name}  ${refs.length} to review');
        for (final ref in refs.take(12)) {
          buffer.writeln('    ${_unitLabel(ref.$1, ref.$2)}');
        }
        if (refs.length > 12) buffer.writeln('    … and ${refs.length - 12} more');
      }
    }
    if (seen.isEmpty) buffer.writeln('Nothing to review in the next $days days.');
    return buffer.toString().trimRight();
  }

  /// What fits in the time you have. The estimate is the median minutes a unit has actually taken in
  /// this profile, so it learns rather than predicts.
  String next({int minutes = 40}) {
    final estimates = _minutesPerUnit();
    final buffer = StringBuffer();
    var left = minutes;
    for (final plan in doc.plans) {
      final got = ledger(plan, today);
      if (got.ledger == null) continue;
      for (final item in got.ledger!.items) {
        for (final row in item.rows) {
          if (row.state != LedgerState.notDone) continue;
          final per = estimates[row.seferId] ?? 6;
          if (per > left) continue;
          left -= per;
          buffer.writeln('${_unitLabel(row.seferId, row.unit).padRight(12)} '
              '${plan.name.padRight(18)} ~${per}m');
        }
      }
    }
    if (buffer.isEmpty) return 'Nothing left that fits in $minutes minutes.';
    buffer.writeln('\n${minutes - left} of $minutes minutes planned.');
    return buffer.toString().trimRight();
  }

  /// Median minutes per unit, per sefer, from marks that recorded a duration.
  Map<String, int> _minutesPerUnit() {
    final bySefer = <String, List<int>>{};
    for (final mark in doc.log.marks) {
      final d = mark.durationMin;
      if (d == null || d <= 0) continue;
      (bySefer[mark.seferId] ??= []).add(d);
    }
    final out = <String, int>{};
    bySefer.forEach((sefer, minutes) {
      minutes.sort();
      out[sefer] = minutes[minutes.length ~/ 2];
    });
    return out;
  }
}

class LedgerOrHealth {
  LedgerOrHealth(this.ledger, this.health);
  final DayLedger? ledger;
  final PlanHealth health;
}
