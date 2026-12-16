import 'package:chovos_hayom/application/asks.dart';
import 'package:chovos_hayom/application/perakim.dart';
import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/core/preferences.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/entities/perek_map.dart';
import 'package:chovos_hayom/domain/repositories/perakim_repository.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:chovos_hayom/domain/usecases/item_when.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import '../domain/plan_ask_reference.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// **One door for an amount** (`R25`): every reader that displays a number asks
/// [PlanAsks], so a boundary plan cannot read as two different numbers on two
/// screens.
///
/// The unit checks below hold the object's own arithmetic; the graph checks hold the
/// *wiring*, which is where the interesting failure lives — a provider that forgets
/// to pass the perek table compiles, runs, and quietly answers with the stated rate.
class _Fixed implements PerakimRepository {
  _Fixed(this.maps);

  final Map<String, PerekMap> maps;

  @override
  Future<Map<String, PerekMap>> load() async => maps;
}

void main() {
  // `dayKindsProvider` reads the profile's preferences, and a preference store is a
  // platform channel; the binding has to exist before any provider does.
  TestWidgetsFlutterBinding.ensureInitialized();

  const berachos = CatalogNode(
    id: 'berachosShas',
    parentId: null,
    name: 'Berachos',
    kind: NodeKind.leaf,
    unitCount: 63,
    unitOffset: 2,
  );
  final catalog = Catalog([berachos]);
  const perekMap = PerekMap(node: berachos, starts: [2, 13, 17, 26]);

  final today = Day.of(DateTime(2026, 3, 10));

  /// A plan walking Berachos, seven dapim a day, whose amount is a boundary when
  /// [until] says so.
  LearningPlan plan({String? until, int unitsPerDay = 7}) => LearningPlan(
    id: 'p',
    name: 'Berachos',
    unitsPerDay: unitsPerDay,
    until: until,
    assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
    items: const [PlanItem(id: 'i1', nodeId: 'berachosShas')],
  );

  LearningEvent done(int unit, Day day) => LearningEvent(
    id: 'e$unit',
    profileId: 'default',
    nodeId: 'berachosShas',
    unitIndex: unit,
    action: EventAction.done,
    occurredAt: day.midnight,
    loggedAt: day.midnight,
    planId: 'p',
  );

  Set<String> noKinds(Day day) => const {};

  group('the object', () {
    test('a plan with no boundary asks exactly what it always did', () {
      final asks = PlanAsks(
        catalog: catalog,
        fold: FoldLog.fold(const []),
        log: LogToModel.of(const [], catalog),
        sefers: SeferIndexOf.of(catalog),
        dayTypes: noKinds,
        perakim: (id) => id == berachos.id ? perekMap : null,
      );
      expect(asks.amountFor(plan(), today), 7);
    });

    test('a boundary plan asks the rest of the perek, from the position', () {
      // Dapim 2–10 done: the learner is on 11, still inside the second perek
      // (13 begins the next one), so the rest of *this* perek is 11 and 12.
      final marks = [for (var u = 2; u <= 10; u++) done(u, today - 1)];
      final asks = PlanAsks(
        catalog: catalog,
        fold: FoldLog.fold(marks),
        log: LogToModel.of(marks, catalog),
        sefers: SeferIndexOf.of(catalog, perakim: (id) => id == berachos.id ? perekMap : null),
        dayTypes: noKinds,
        perakim: (id) => id == berachos.id ? perekMap : null,
      );
      expect(asks.amountFor(plan(until: PlanAskReference.perek), today), 2);
    });

    test('a row that names the day wins over the boundary (`R3`)', () {
      // The boundary is the *base*; a weekday row stands in its place. `PlanAsks`
      // could get this wrong by reading the boundary outside `DayAmount`, and that
      // is the only thing it can get wrong — so it is checked here.
      const weekly = WhenTable([
        WhenRow(kind: WhenKind.weekday, amount: 3, weekday: 3),
      ]);
      final asks = PlanAsks(
        catalog: catalog,
        fold: FoldLog.fold([for (var u = 2; u <= 10; u++) done(u, today - 1)]),
        log: LogToModel.of([for (var u = 2; u <= 10; u++) done(u, today - 1)], catalog),
        sefers: SeferIndexOf.of(catalog, perakim: (id) => id == berachos.id ? perekMap : null),
        dayTypes: noKinds,
        perakim: (id) => id == berachos.id ? perekMap : null,
      );
      final wednesday = Day.of(DateTime(2026, 3, 11)); // a Wednesday: weekday 3
      expect(
        asks.amountFor(
          const LearningPlan(
            id: 'p',
            name: 'Berachos',
            unitsPerDay: 7,
            until: PlanAskReference.perek,
            when: weekly,
            assignments: [PlanAssignment(id: 'a', rule: DailyRule())],
            items: [PlanItem(id: 'i1', nodeId: 'berachosShas')],
          ),
          wednesday,
        ),
        3,
      );
    });

    test('and without a table it asks its stated rate, not nothing', () {
      final asks = PlanAsks(
        catalog: catalog,
        fold: FoldLog.fold([done(2, today - 1)]),
        log: LogToModel.of([done(2, today - 1)], catalog),
        sefers: SeferIndexOf.of(catalog),
        dayTypes: noKinds,
        perakim: null,
      );
      expect(
        asks.amountFor(plan(until: PlanAskReference.perek), today),
        7,
        reason: 'a missing table is a fact about the data, not about the learner',
      );
    });
  });

  group('the graph', () {
    /// The provider graph with the three tables a boundary amount reads, replaced.
    ///
    /// `foldProvider` is overridden rather than seeded through the log: this group
    /// is about the **wiring** — does the provider hand the fold and the table to the
    /// ask — and a repository stream would make the check depend on Drift's delivery
    /// timing. The day sheet's own tests cover a real repository end to end.
    Future<ProviderContainer> container({
      List<LearningEvent> marks = const [],
      required PerakimRepository perakim,
    }) async {
      final c = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(
            InMemoryPreferences({PrefKeys.activeProfileId: 'default'}),
          ),
          // The merged catalog, replaced whole. Its two halves are a future and a
          // stream, and waiting on either would make this check about delivery timing
          // rather than about the wiring it exists to hold.
          mergedCatalogProvider.overrideWithValue(AsyncValue.data(catalog)),
          foldProvider.overrideWithValue(AsyncValue.data(FoldLog.fold(marks))),
          // **Both readings of the same log, both as values.** The amount is answered by the
          // model package, which reads marks rather than the fold, so this check has to hand
          // it the log too — a graph test that fed one and not the other would be exercising
          // the fallback (`DayAmount.of`) and calling it the boundary answer.
          modelLogProvider.overrideWithValue(LogToModel.of(marks, catalog)),
          perakimRepositoryProvider.overrideWithValue(perakim),
        ],
      );
      addTearDown(c.dispose);
      // The table is the one async input left. An empty catalog would answer `0` —
      // the one wrong answer this design rules out — so the catalog is replaced with
      // a value rather than left to load.
      await c.read(perekMapsProvider.future);
      return c;
    }

    test('a boundary plan answers from the log through the provider', () async {
      // Dapim 2–10 done, so the learner is on 11 and the rest of that perek is two
      // dapim. `11` would also be a wrong answer this check catches: that is what the
      // ask says with the table but **without** the marks, so the two inputs are
      // pinned separately rather than together.
      final c = await container(
        marks: [for (var u = 2; u <= 10; u++) done(u, today - 1)],
        perakim: _Fixed(const {'berachosShas': perekMap}),
      );
      expect(c.read(planAsksProvider).amountFor(plan(until: 'perek'), today), 2);
    });

    test('and with the marks but no table it is the rate', () async {
      final c = await container(
        marks: [for (var u = 2; u <= 10; u++) done(u, today - 1)],
        perakim: _Fixed(const {}),
      );
      expect(c.read(planAsksProvider).amountFor(plan(until: 'perek'), today), 7);
    });

    test('and with the table but no marks it is the whole first perek', () async {
      final c = await container(perakim: _Fixed(const {'berachosShas': perekMap}));
      expect(
        c.read(planAsksProvider).amountFor(plan(until: 'perek'), today),
        11,
        reason: 'the first perek is dapim 2–12, and the plan has not begun it',
      );
    });
  });
}
