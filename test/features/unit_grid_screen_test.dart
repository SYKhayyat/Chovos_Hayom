import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/features/unit_grid/unit_grid_screen.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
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
  Widget grid(ProgressRepository repo, {String id = 'shas.moed.shabbos'}) =>
      ProviderScope(
        overrides: [
          catalogRepositoryProvider.overrideWithValue(FakeCatalogRepository()),
          progressRepositoryProvider.overrideWithValue(repo),
        ],
        child: localizedApp(home: UnitGridScreen(nodeId: id)),
      );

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
}
