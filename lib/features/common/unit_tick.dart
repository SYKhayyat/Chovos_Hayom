import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/day.dart';
import '../../domain/usecases/day_ledger.dart';
import 'guarded.dart';

/// How a tick is drawn. The write is identical either way — that is the point.
enum TickVariant {
  /// The day sheet's checkbox, beside a row that names the unit.
  checkbox,

  /// The Today screen's filled button, in a list where the row already says
  /// what the unit is.
  button,
}

/// **The one place a unit is ticked** (step 3 of the sequencing).
///
/// Before this, four surfaces wrote the same event with four slightly different
/// arguments, and the differences were not deliberate: one omitted the plan id,
/// one omitted the day, one wrote `undone` with no day so an un-tick in the past
/// took back the most recent tick instead of that day's. Each of those is a
/// separate bug that only existed because the write was copied.
///
/// So the widget owns the whole statement, and a surface chooses only:
///
/// * **which unit** — node, unit, and the day the work is *for* (never "now": a
///   tick made on Friday for last Thursday belongs to Thursday);
/// * **whose mark** — [planId] when a plan asked, `null` when the grid or the
///   tree did, because a claim about the learner must not count towards a plan
///   and must not take work back from one (`R2`);
/// * **which pass** — [occurrence], so a plan asking for a unit three times
///   shows three rows and a tap lands on the one that was tapped;
/// * **how it looks** — [TickVariant], and nothing else.
///
/// It deliberately does **not** decide the state. [done] comes from the ledger,
/// which reads the log: a tick that remembered its own state would disagree with
/// every other view of the same event.
class UnitTick extends ConsumerWidget {
  const UnitTick({
    super.key,
    required this.nodeId,
    required this.unitIndex,
    required this.day,
    required this.done,
    this.planId,
    this.variant = TickVariant.checkbox,
    this.label,
    this.whatDone,
    this.whatUndone,
  });

  /// The leaf being ticked.
  final String nodeId;
  final int unitIndex;

  /// The day the work is **for**.
  final Day day;

  /// Whether the log already says this unit is done, for [planId] when one is
  /// given and for anyone when it is not.
  final bool done;

  /// The plan that asked for this unit, or null for a claim about the learner.
  final String? planId;

  final TickVariant variant;

  /// The button's label, in [TickVariant.button].
  final String? label;

  /// What to say the write is doing, and what it achieved. Both are the
  /// surfaces' wording, so this widget carries no strings of its own.
  final String? whatDone;
  final String? whatUndone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    switch (variant) {
      case TickVariant.checkbox:
        return Checkbox(
          // Keyed by unit and pass: a day can hold the same unit twice when two
          // plans contribute it, or three times when one plan asks for repeats.
          key: ValueKey('tick-$nodeId-$unitIndex'),
          value: done,
          onChanged: (v) => write(context, ref, to: v == true),
        );
      case TickVariant.button:
        return FilledButton(
          onPressed: () => write(context, ref, to: true),
          child: Text(label ?? ''),
        );
    }
  }

  /// Writes the mark.
  Future<void> write(
    BuildContext context,
    WidgetRef ref, {
    required bool to,
  }) => tickUnit(
    context,
    ref,
    nodeId: nodeId,
    unitIndex: unitIndex,
    day: day,
    to: to,
    planId: planId,
    what: to ? whatDone : whatUndone,
  );
}

/// **The statement itself**, in one place: this unit, this day, on whose behalf.
///
/// A widget is one way to reach it; so is the day sheet's checkbox, a cycle's
/// button, or a keyboard action. Nothing else in the app should write a `done`
/// or `undone` for a unit a schedule is showing — the four copies this replaces
/// had already drifted apart in three ways (a missing plan id, a missing day, and
/// an un-tick that reached for the latest mark rather than the named day's).
Future<bool> tickUnit(
  BuildContext context,
  WidgetRef ref, {
  required String nodeId,
  required int unitIndex,
  required Day day,
  required bool to,
  String? planId,
  String? what,
  String? success,
}) async {
  final logger = ref.read(loggingServiceProvider);
  return guarded(
    context,
    ref,
    () => to
        ? logger.markDone(
            nodeId,
            unitIndex,
            occurredAt: day.midnight,
            planId: planId,
          )
        : logger.markUndone(
            nodeId,
            unitIndex,
            // Named day, so an un-tick takes back **that** day's tick. A tick
            // made in the past is ordinary, and reaching for "the most recent"
            // would take back work the user did not point at.
            occurredAt: day.midnight,
            planId: planId,
          ),
    what: what ?? '',
    success: success,
  );
}

/// Whether a row's tick should read as done, from a ledger unit.
///
/// One expression rather than four: every surface that shows a plan's day asked
/// [LedgerUnit.doneHere] directly, which is right — but the day sheet also has
/// to know that an unticked row may still be **recorded** elsewhere, and reading
/// the two states from one place is what keeps them from drifting.
bool tickIsDone(LedgerUnit unit) => unit.doneHere;
