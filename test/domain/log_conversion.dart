import 'package:chovos_model/chovos_model.dart' as model;

import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';

/// **The app's event log as the package's mark log** (`comtai` #3, step 4).
///
/// These two are close but not identical, and the differences are the whole reason this is
/// written down rather than assumed:
///
/// * the app orders events by `loggedAt` **then id**; the package orders marks by `seq`. The
///   fold's answer to "which of these two is the last word" depends on that order, so the
///   conversion assigns `seq` from the app's own ordering and the two cannot disagree.
/// * the app's event carries a `DateTime` when something happened and a `DateTime` when it was
///   recorded; the package's mark carries one `Day`, which is the **learned** day — the day a
///   plan counts work on. `loggedAt` only orders, it never dates.
/// * the actions line up one to one: `done`, `undone`, `reviewed`.
class LogConversion {
  LogConversion._();

  /// [events] as a package [model.Log], in the app's own fold order.
  static model.Log of(Iterable<LearningEvent> events) {
    final sorted = events.toList()
      ..sort((a, b) {
        final c = a.loggedAt.compareTo(b.loggedAt);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    return model.Log([
      for (var i = 0; i < sorted.length; i++) markOf(sorted[i], seq: i),
    ]);
  }

  /// One event as one mark. [seq] is the event's place in the fold order.
  static model.Mark markOf(LearningEvent event, {required int seq}) => model.Mark(
    id: event.id,
    seq: seq,
    seferId: event.nodeId,
    unit: event.unitIndex,
    day: model.Day(Day.of(event.occurredAt).ordinal),
    kind: switch (event.action) {
      EventAction.done => model.MarkKind.done,
      EventAction.undone => model.MarkKind.undone,
      EventAction.reviewed => model.MarkKind.reviewed,
    },
    layers: event.layers,
    batchId: event.batchId,
    planId: event.planId,
  );
}
