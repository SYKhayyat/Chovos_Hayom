import 'package:chovos_model/chovos_model.dart' as model;

import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/layer.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';

/// **Do the app's fold and the package's log read the same marks the same way?**
///
/// Adoption step 4 replaces `LogFold`'s *interpretation* of the log with the package's, while
/// the app keeps the fold as its index. That is only safe if the two agree about every
/// question both can answer — and the answers are not obvious from either side's code:
///
/// * **last word wins, per layer** (`F11`) — un-marking Rashi leaves the text learned;
/// * a **review** counts as a pass but is not a learning day (`R20`);
/// * a tick with **no plan** is learned and belongs to nobody (`R2`).
///
/// Every case below is a sequence of events, both models folded, and the six questions both
/// can answer compared. A case that only one side can answer is not compared here, and that
/// is deliberate: `LogFold` also carries review counts, annotations and per-day passes scoped
/// to a plan, which the package's `Log` does not index — those stay the app's.
const sefer = 'shabbos';

/// A one-sefer catalog numbered from 1, so this file can ask about the **rules** without the
/// printed-number shift being the thing under test. The shift has its own check.
final catalog = Catalog(const [
  CatalogNode(
    id: 'shabbos',
    parentId: null,
    name: 'Shabbos',
    kind: NodeKind.leaf,
    unitCount: 63,
    unitOffset: 1,
  ),
]);
const plan = 'p';
const other = 'q';

var _seq = 0;

DateTime at(int day, [int hour = 9]) =>
    DateTime.utc(2026, 3, 1 + day, hour);

LearningEvent event(
  int unit,
  EventAction action, {
  int day = 0,
  int? loggedDay,
  String? planId = plan,
  List<String> layers = const [mainLayerId],
  String? id,
  int? order,
}) => LearningEvent(
  id: id ?? 'e${_seq++}',
  profileId: 'me',
  nodeId: sefer,
  unitIndex: unit,
  action: action,
  occurredAt: at(day),
  // `loggedAt` orders the fold and `occurredAt` dates the work; they are separate on purpose, and
  // a case below needs them to disagree.
  loggedAt: at(loggedDay ?? day, order ?? 9),
  layers: layers,
  planId: planId,
);

/// Everything both models can answer, asked of one unit.
///
/// The pairs are chosen so each one is **the same question** on both sides. That is not automatic:
/// the app has "when it was learned" and "when it was last touched", and the package has one helper
/// per question rather than one helper with a flag, precisely so a reader cannot pick the wrong one
/// by accident.
Map<String, Object?> answers(List<LearningEvent> events, int unit) {
  final fold = FoldLog.fold(events);
  final log = LogToModel.of(events, catalog);
  int? dayOf(DateTime? moment) => moment == null ? null : Day.of(moment).ordinal;
  int? ordinalOf(model.Day? day) => day?.ordinal;
  return {
    // F11 — which layers are done, last word per layer.
    'layers': (fold.completedLayers(sefer, unit).toList()..sort()).join(','),
    'layers(package)': (log.completedLayers(sefer, unit).toList()..sort()).join(','),
    // R2 — learned at all, and learned by this plan.
    'learned now': fold.doneAt(sefer, unit) != null,
    'package learned now': log.isDone(sefer, unit),
    'done for the plan': fold.isDoneFor(plan, sefer, unit),
    'package done for the plan': log.isDoneFor(plan, sefer, unit),
    // Passes in force, both scopes.
    'passes': fold.passesFor(plan, sefer, unit),
    'package passes': log.passesFor(plan, sefer, unit),
    // When it was learned — a review does not move this.
    'learned on': dayOf(fold.doneAt(sefer, unit)),
    'package learned on': ordinalOf(log.lastDoneDay(sefer, unit)),
    'plan learned on': dayOf(fold.doneAtFor(plan, sefer, unit)),
    'package plan learned on': ordinalOf(log.lastDoneDayFor(plan, sefer, unit)),
    // When it was last touched — a review restarts this one (R20).
    'touched on': dayOf(fold.touchedAt(sefer, unit)),
    'package touched on': ordinalOf(log.lastLearningDay(sefer, unit)),
    'plan touched on': dayOf(fold.touchedAtFor(plan, sefer, unit)),
    'package plan touched on': ordinalOf(log.lastLearningDayFor(plan, sefer, unit)),
  };
}

void main() {
  setUp(() => _seq = 0);

  /// Compares a unit's answers on both sides, naming the pair in the failure.
  void same(List<LearningEvent> events, int unit) {
    final a = answers(events, unit);
    for (final pair in const [
      ('layers', 'layers(package)'),
      ('learned now', 'package learned now'),
      ('done for the plan', 'package done for the plan'),
      ('passes', 'package passes'),
      ('learned on', 'package learned on'),
      ('plan learned on', 'package plan learned on'),
      ('touched on', 'package touched on'),
      ('plan touched on', 'package plan touched on'),
    ]) {
      expect(
        a[pair.$1],
        a[pair.$2],
        reason: '${pair.$1} on $sefer#$unit',
      );
    }
  }

  test('a plain done is done on both sides', () {
    final events = [event(3, EventAction.done)];
    same(events, 3);
    expect(answers(events, 3)['done for the plan'], isTrue, reason: 'not vacuous');
  });

  test('a done then an undone leaves nothing', () {
    final events = [
      event(3, EventAction.done, order: 9),
      event(3, EventAction.undone, order: 10),
    ];
    same(events, 3);
    expect(answers(events, 3)['layers'], '', reason: 'the un-mark is the last word');
  });

  test('un-marking one mefarshim leaves the text learned (F11)', () {
    // The case the package had to learn: a mark says *which* layers it covers, so the log
    // can answer "Rashi is un-ticked, the daf is still learned" — and both models must.
    final events = [
      event(3, EventAction.done, layers: const [mainLayerId, 'rashi']),
      event(3, EventAction.undone, layers: const ['rashi'], order: 10),
    ];
    same(events, 3);
    expect(answers(events, 3)['layers'], mainLayerId);
  });

  test('a review is a pass but not a learning day (R20)', () {
    final events = [
      event(3, EventAction.done, day: 0),
      event(3, EventAction.reviewed, day: 10),
    ];
    same(events, 3);
    expect(
      answers(events, 3)['learned on'],
      Day.of(at(0)).ordinal,
      reason: 'still the day it was learned',
    );
    expect(answers(events, 3)['passes'], 1, reason: 'a review is not a second done');
    expect(
      answers(events, 3)['touched on'],
      Day.of(at(10)).ordinal,
      reason: 'but it does restart the clock',
    );
  });

  test('two ticks on the same day are two passes on both sides', () {
    final events = [
      event(3, EventAction.done, order: 9),
      event(3, EventAction.done, order: 10),
    ];
    same(events, 3);
    expect(answers(events, 3)['passes'], 2);
  });

  test('a grid tick is learned and belongs to no plan (R2)', () {
    final events = [
      event(3, EventAction.done, planId: null),
    ];
    same(events, 3);
    expect(answers(events, 3)['learned on'], isNotNull);
    expect(answers(events, 3)['done for the plan'], isFalse, reason: 'nobody owns it');
  });

  test('two plans ticking one unit each keep their own pass', () {
    final events = [
      event(3, EventAction.done, order: 9),
      event(3, EventAction.done, planId: other, order: 10),
    ];
    final fold = FoldLog.fold(events);
    final log = LogToModel.of(events, catalog);
    for (final id in [plan, other]) {
      expect(fold.passesFor(id, sefer, 3), log.passesFor(id, sefer, 3));
      expect(fold.isDoneFor(id, sefer, 3), log.isDoneFor(id, sefer, 3));
    }
  });

  test('the order events were written in decides the last word, not the day', () {
    // A unit marked done **for a later day** but written first, then un-marked: the un-mark
    // is the last word even though the done claims a later date. Both sides have to read the
    // log by append order and not by the dates on it.
    final events = [
      // Learned "for" a later day but written first, and un-ticked second: the un-tick is the last
      // word even though the tick it takes back claims the later date.
      event(3, EventAction.done, day: 5, loggedDay: 0),
      event(3, EventAction.undone, day: 1, loggedDay: 2),
    ];
    same(events, 3);
    expect(answers(events, 3)['layers'], '', reason: 'written later wins');
  });

  test('one unit, a year of events, and both still agree', () {
    // A mixed history rather than a hand-picked pair: whatever the rules are, they are applied
    // the same way to the same log.
    final events = <LearningEvent>[
      event(1, EventAction.done, day: 0),
      event(1, EventAction.reviewed, day: 5),
      event(2, EventAction.done, day: 1, planId: null),
      event(2, EventAction.reviewed, day: 20),
      event(3, EventAction.done, day: 2, layers: const [mainLayerId, 'rashi']),
      event(3, EventAction.undone, day: 3, layers: const ['rashi']),
      event(3, EventAction.done, day: 4, planId: other),
      event(4, EventAction.done, day: 5),
      event(4, EventAction.undone, day: 6),
      event(4, EventAction.done, day: 7, layers: const [mainLayerId]),
      event(5, EventAction.done, day: 400),
    ];
    for (final unit in [1, 2, 3, 4, 5, 6]) {
      same(events, unit);
    }
  });
}
