import 'dart:convert';

import 'package:chovos_hayom/application/plans.dart';
import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/core/preferences.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/features/unit_grid/unit_grid_screen.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/repositories/progress_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_catalog.dart';
import '../support/localized_app.dart';
import '../support/memory_database.dart';

/// The grid is addressed by id, which is what makes `/sefer/<id>` a route — and
/// what fixes a staleness bug on the way. Holding a `CatalogNode` froze the
/// screen at the moment it was pushed, so an edit made while it was open (from
/// the tree behind it, or from another profile's data arriving) was invisible
/// until you backed out and came in again.
void main() {
  Widget grid(
    ProgressRepository repo, {
    String id = 'shas.moed.shabbos',
    InMemoryPreferences? prefs,
  }) => ProviderScope(
    overrides: [
      catalogRepositoryProvider.overrideWithValue(FakeCatalogRepository()),
      progressRepositoryProvider.overrideWithValue(repo),
      if (prefs != null) appPreferencesProvider.overrideWithValue(prefs),
    ],
    child: localizedApp(home: UnitGridScreen(nodeId: id)),
  );

  /// A plan that is racing a date for Shabbos — what the grid's flag writes.
  InMemoryPreferences withTarget() => InMemoryPreferences({
    PrefKeys.scoped('default', PrefKeys.plans): jsonEncode(
      PlansConfig(
        plans: [
          LearningPlan(
            id: 'target-shabbos',
            name: 'Shabbos',
            unitsPerDay: 2,
            startDay: Day.of(DateTime(2026, 1, 5)),
            items: [
              PlanItem(
                id: 'target-shabbos-1',
                nodeId: 'shas.moed.shabbos',
                startUnit: 2,
                finishBy: Day.of(DateTime(2026, 4, 11)),
              ),
            ],
          ),
        ],
      ).toJson(),
    ),
  });

  testWidgets('the title follows a rename made while the grid is open', (
    tester,
  ) async {
    final repo = memoryRepository();
    await tester.pumpWidget(grid(repo));
    await tester.pumpAndSettle();
    expect(find.text('Shabbos'), findsOneWidget);

    await repo.addCustomNode(
      'default',
      fakeCatalog().byId('shas.moed.shabbos')!.copyWith(name: 'Shabbos ב'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Shabbos ב'), findsOneWidget);
    expect(find.text('Shabbos'), findsNothing);
  });

  testWidgets('a unit count raised while the grid is open grows the grid', (
    tester,
  ) async {
    final repo = memoryRepository();
    await tester.pumpWidget(grid(repo));
    await tester.pumpAndSettle();

    await repo.addCustomNode(
      'default',
      fakeCatalog().byId('shas.moed.shabbos')!.copyWith(unitCount: 3),
    );
    await tester.pumpAndSettle();

    // Offset 2, three units: 2, 3, 4 — and nothing beyond.
    expect(find.text('4'), findsOneWidget);
    expect(find.text('5'), findsNothing);
  });

  testWidgets('tapping a cell makes the same mark as the day sheet', (
    tester,
  ) async {
    // Step 3: one statement, four surfaces. The grid's difference is what it
    // *omits*, and both omissions are rules rather than accidents — the day is
    // the clock's (a cell has no day of its own) and the plan is nobody's (R2:
    // a claim about the learner counts towards no plan).
    final repo = memoryRepository();
    await tester.pumpWidget(grid(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();

    final marks = await repo.getEvents('default');
    expect(marks, hasLength(1));
    expect(marks.single.action, EventAction.done);
    expect(marks.single.nodeId, 'shas.moed.shabbos');
    expect(marks.single.unitIndex, 2);
    expect(marks.single.planId, isNull);
  });

  testWidgets(
    'an id that does not resolve says so instead of spinning forever',
    (tester) async {
      await tester.pumpWidget(grid(memoryRepository(), id: 'gone'));
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('no longer exists'), findsOneWidget);
    },
  );

  testWidgets('a finish date is a strip at the top, and unsetting it undoes', (
    tester,
  ) async {
    // This is what a goal became: the same one-tap "finish this sefer by then",
    // written as a plan step (`R22`) and read back through `PlanTargets` — so the
    // strip and the plan screen cannot report the sefer's date two ways.
    final prefs = withTarget();
    await tester.pumpWidget(grid(memoryRepository(), prefs: prefs));
    await tester.pumpAndSettle();

    expect(find.textContaining('by 2026-04-11'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove finish date'));
    await tester.pumpAndSettle();

    // The date is gone from the plan on disk, named in the report, and the strip
    // is gone from the screen.
    final saved =
        jsonDecode(prefs.getString(PrefKeys.scoped('default', PrefKeys.plans))!)
            as Map;
    final plan = PlansConfig.fromJson(
      saved.cast<String, dynamic>(),
    ).plans.single;
    expect(plan.items.single.finishBy, isNull);
    expect(find.textContaining('by 2026-04-11'), findsNothing);
    expect(find.textContaining('Finish date for'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    // The undo is a write like any other: it reports through the guard, which
    // means it completes on a later turn of the event loop rather than inside the
    // tap.
    await tester.pumpAndSettle();
    await tester.pump();


    expect(
      find.textContaining('by 2026-04-11'),
      findsOneWidget,
      reason: 'the undo writes the whole previous plan back, so the date returns',
    );
  });

  testWidgets('the flag is off for a sefer with nothing left to plan', (
    tester,
  ) async {
    // Every unit of a two-daf Shabbos is done, so a finish date would be a date
    // for work that does not exist. Disabled rather than absent: the control is
    // still where it always is.
    final repo = memoryRepository();
    await repo.addCustomNode(
      'default',
      fakeCatalog().byId('shas.moed.shabbos')!.copyWith(unitCount: 2),
    );
    for (final unit in [2, 3]) {
      await repo.addEvent(
        LearningEvent(
          id: 'e$unit',
          profileId: 'default',
          nodeId: 'shas.moed.shabbos',
          unitIndex: unit,
          action: EventAction.done,
          occurredAt: DateTime(2026, 1, 1),
          loggedAt: DateTime(2026, 1, 1),
        ),
      );
    }

    await tester.pumpWidget(grid(repo));
    await tester.pumpAndSettle();

    final flag = find.widgetWithIcon(IconButton, Icons.flag_outlined);
    await tester.ensureVisible(flag);
    expect(tester.widget<IconButton>(flag).onPressed, isNull);
  });
}
