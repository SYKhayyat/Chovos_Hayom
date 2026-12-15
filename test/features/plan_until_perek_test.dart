import 'dart:convert';

import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/application/stats.dart';
import 'package:chovos_hayom/core/preferences.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/repositories/perakim_repository.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/application/plans.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:chovos_hayom/features/planner/edit_plan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_catalog.dart';
import '../support/localized_app.dart';
import '../support/memory_database.dart';

/// `R25` on the editor: **a plan can say "finish the perek"** — and only when the
/// app has a map to read it from (`F2`).
///
/// The switch is the whole authoring surface, so what these pin is the three states
/// it can be in: shown and off, shown and on, and **not shown at all** for a sefer
/// whose perakim nobody has a table for.
class _Maps implements PerakimRepository {
  _Maps(this.maps);

  final Map<String, PerekMap> maps;

  @override
  Future<Map<String, PerekMap>> load() async => maps;
}

void main() {
  late InMemoryPreferences prefs;

  // The fake catalog's Shabbos: 156 dapim from daf 2.
  const shabbos = 'shas.moed.shabbos';
  const shabbosNode = CatalogNode(
    id: shabbos,
    parentId: 'shas.moed',
    name: 'Shabbos',
    kind: NodeKind.leaf,
    unitCount: 156,
    unitOffset: 2,
  );
  const withMap = {
    shabbos: PerekMap(node: shabbosNode, starts: [2, 20, 40]),
  };

  setUp(() => prefs = InMemoryPreferences());

  PlansConfig config() {
    final raw =
        prefs.getString(PrefKeys.scoped('default', PrefKeys.plans)) ?? '{}';
    return PlansConfig.fromJson((jsonDecode(raw) as Map<String, dynamic>));
  }

  /// A stored plan on Shabbos, as the editor would find it.
  Future<void> seed({String? until}) async {
    await prefs.setString(
      PrefKeys.scoped('default', PrefKeys.plans),
      jsonEncode(
        PlansConfig(
          plans: [
            LearningPlan(
              id: 'p',
              name: 'Daf Yomi',
              unitsPerDay: 7,
              until: until,
              assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
              items: const [PlanItem(id: 'i1', nodeId: shabbos)],
            ),
          ],
        ).toJson(),
      ),
    );
  }

  Future<void> pump(WidgetTester tester, {String? map = 'shabbos'}) async {
    tester.view.devicePixelRatio = 1.0;
    // Tall enough that the whole form lays out and a control below the fold can be
    // tapped without a scroll dance.
    tester.view.physicalSize = const Size(800, 2600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          catalogRepositoryProvider.overrideWithValue(FakeCatalogRepository()),
          progressRepositoryProvider.overrideWithValue(memoryRepository()),
          clockProvider.overrideWithValue(() => DateTime(2026, 1, 10)),
          perakimRepositoryProvider.overrideWithValue(
            _Maps(map == null ? const {} : withMap),
          ),
        ],
        child: localizedApp(home: const EditPlanScreen(planId: 'p')),
      ),
    );
    await tester.pumpAndSettle();
  }

  final switchFinder = find.byKey(const ValueKey('plan-until-perek'));

  testWidgets('a sefer with a map offers the switch, and it saves', (
    tester,
  ) async {
    await seed();
    await pump(tester);

    expect(switchFinder, findsOneWidget);
    expect(find.text('Finish the perek'), findsOneWidget);

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(config().plans.single.until, 'perek');
  });

  testWidgets('a sefer without one is never offered it', (tester) async {
    await seed();
    await pump(tester, map: null);

    expect(
      switchFinder,
      findsNothing,
      reason: 'a boundary nobody can compute is not a setting',
    );
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(config().plans.single.until, isNull);
  });

  testWidgets('and a saved boundary survives a save without the map (F26)', (
    tester,
  ) async {
    // The data file went missing, or the sefer moved: the editor cannot offer the
    // switch, and must not drop the flag either — it keeps it and shows it, so the
    // one screen a user can look at still says why his day is what it is.
    await seed(until: 'perek');
    await pump(tester, map: null);

    expect(switchFinder, findsOneWidget);
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(config().plans.single.until, 'perek');
  });
}
