import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:chovos_hayom/domain/usecases/review_due.dart';
import 'package:flutter_test/flutter_test.dart';

/// #45 / `R20` — spaced repetition as a scope, not a scheduler.
///
/// **What this file holds**: a window is a *minimum age*; a review restarts the
/// clock; windows union rather than stack; and the due set is read from the
/// plan's own marks, so a unit learned somewhere else is not this plan's to
/// review. Every one of those is a claim a scheduler would have had to store
/// state to make, and each of them has a failure mode that looks like a
/// plausible schedule: a band instead of a minimum silently drops work you
/// skipped, and a shared clock makes two plans review each other's units.
final today = Day.of(DateTime.utc(2026, 3, 10));

/// The one sefer these events belong to, numbered from 1 so a unit index *is* its number —
/// this file is about the due set, not about the printed-number translation.
final catalog = Catalog(const [
  CatalogNode(
    id: 'n',
    parentId: null,
    name: 'N',
    kind: NodeKind.leaf,
    unitCount: 63,
    unitOffset: 1,
  ),
]);
DateTime at(int daysAgo) =>
    DateTime.utc(2026, 3, 10).subtract(Duration(days: daysAgo));

var _seq = 0;

LearningEvent done(
  int unit,
  int daysAgo, {
  String node = 'n',
  String? planId = 'p',
}) => LearningEvent(
  id: 'e${_seq++}',
  profileId: 'me',
  nodeId: node,
  unitIndex: unit,
  action: EventAction.done,
  occurredAt: at(daysAgo),
  loggedAt: at(daysAgo),
  planId: planId,
);

LearningEvent reviewed(
  int unit,
  int daysAgo, {
  String node = 'n',
  String? planId = 'p',
}) => LearningEvent(
  id: 'e${_seq++}',
  profileId: 'me',
  nodeId: node,
  unitIndex: unit,
  action: EventAction.reviewed,
  occurredAt: at(daysAgo),
  loggedAt: at(daysAgo),
  planId: planId,
);

LearningEvent undone(
  int unit,
  int daysAgo, {
  String node = 'n',
  String? planId = 'p',
}) => LearningEvent(
  id: 'e${_seq++}',
  profileId: 'me',
  nodeId: node,
  unitIndex: unit,
  action: EventAction.undone,
  occurredAt: at(daysAgo),
  loggedAt: at(daysAgo),
  planId: planId,
);

List<ReviewUnit> due(
  List<LearningEvent> events, {
  List<int> windows = const [7],
  String planId = 'p',
  Day? day,
}) => ReviewDue.of(
  planId: planId,
  day: day ?? today,
  windows: windows,
  log: LogToModel.of(events, catalog),
  catalog: catalog,
);

List<int> unitsOf(List<ReviewUnit> due) => [for (final d in due) d.unitIndex];

void main() {
  setUp(() => _seq = 0);

  group('a window is a minimum age', () {
    test('a unit learned eight days ago is due on a seven-day window', () {
      expect(unitsOf(due([done(1, 8)])), [1]);
    });

    test('and one learned six days ago is not', () {
      expect(due([done(1, 6)]), isEmpty);
    });

    test('a unit learned exactly seven days ago is due', () {
      // The boundary is the promise: "review what is at least a week old" has to
      // include the week, or the day you come back to it is the day it is not
      // there.
      expect(unitsOf(due([done(1, 7)])), [1]);
    });

    test('and a unit touched today is not due, whatever the window', () {
      // Guard 5 of the plan: a review reads marks dated **strictly before** the
      // day. Windows are whole days and at least one, so "today" can never
      // satisfy one — which is what stops a step asking for the work it just had
      // done, and what makes a plan's own day list stable.
      expect(due([done(1, 0)]), isEmpty);
      expect(due([done(1, 0)], windows: const [1]), isEmpty);
      expect(due([done(1, 0)], windows: const [1, 7, 30]), isEmpty);
    });

    test('a skipped review is still owed tomorrow', () {
      // No missed-window deadline: the age only grows, so a window you skipped
      // stays satisfied instead of expiring.
      expect(unitsOf(due([done(1, 40)])), [1]);
    });
  });

  group('a review restarts the clock', () {
    test('so a reviewed unit is not due again on the same window', () {
      final events = [done(1, 40), reviewed(1, 3)];
      expect(due(events), isEmpty);
    });

    test('and is due again a window after the review, not the learning', () {
      // Learned 40 days ago, reviewed 8 days ago: due off the review. Counting
      // from the learning date would have called this due 32 days early.
      final events = [done(1, 40), reviewed(1, 8)];
      final list = due(events);
      expect(unitsOf(list), [1]);
      expect(list.single.ageDays, 8);
    });
  });

  group('windows union', () {
    test('a unit over three windows is one unit, not three', () {
      expect(unitsOf(due([done(1, 200)], windows: [7, 30, 180])), [1]);
    });

    test('a unit inside only the widest window is due', () {
      expect(unitsOf(due([done(1, 20)], windows: const [7, 30])), [1]);
    });

    test('and one younger than every window is not', () {
      expect(due([done(1, 20)], windows: const [30, 180]), isEmpty);
    });

    test('no windows means nothing asked, not everything', () {
      // A review item that has not said how old "old" is has not asked for
      // anything — the same rule an empty amount table follows.
      expect(due([done(1, 400)], windows: const []), isEmpty);
    });
  });

  group('whose marks count', () {
    test('only this plan’s own — a grid tick belongs to nobody', () {
      // `R2`: provenance is membership. The unit is learned, which the fold
      // records, but this plan never asked for it, so reviewing it would be
      // reviewing work the plan does not own.
      expect(due([done(1, 30, planId: null)]), isEmpty);
    });

    test('and another plan’s mark is not this plan’s', () {
      expect(due([done(1, 30, planId: 'other')]), isEmpty);
    });

    test('a unit taken back is not due, however old the tick', () {
      final events = [done(1, 30), undone(1, 30)];
      expect(due(events), isEmpty);
    });

    test('a review from the grid does not restart the plan’s clock', () {
      // The pass exists and counts as chazara, but it was not the plan's, so the
      // unit's age for this plan is still the learning date.
      final events = [done(1, 40), reviewed(1, 2, planId: null)];
      final list = due(events);
      expect(unitsOf(list), [1]);
      expect(list.single.ageDays, 40);
    });
  });

  group('the order of the list', () {
    test('most overdue first', () {
      final events = [done(1, 20), done(2, 60), done(3, 8)];
      expect(unitsOf(due(events)), [2, 1, 3]);
    });

    test('ties break on node then unit, so the list is stable', () {
      final events = [
        done(3, 20, node: 'b'),
        done(1, 20, node: 'b'),
        done(2, 20, node: 'a'),
      ];
      expect(unitsOf(due(events)), [2, 1, 3]);
    });
  });

  group('when it comes due', () {
    test('is the smallest window after the last mark', () {
      expect(ReviewDue.dueOn(lastAt: at(0), windows: [7, 30]), today + 7);
    });

    test('and an empty window list has no date at all', () {
      expect(ReviewDue.dueOn(lastAt: at(0), windows: const []), isNull);
    });
  });
}
