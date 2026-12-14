import 'dart:convert';

import 'package:chovos_hayom/application/plans.dart';
import 'package:chovos_hayom/application/providers.dart';
import 'package:chovos_hayom/application/stats.dart';
import 'dart:io';

import 'package:chovos_hayom/core/daf_yomi.dart';
import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/data/catalog/json_catalog_repository.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/repositories/catalog_repository.dart';
import 'package:chovos_hayom/domain/usecases/daf_yomi_plan.dart';
import 'package:chovos_hayom/core/preferences.dart';
import 'package:chovos_hayom/domain/repositories/progress_repository.dart';
import 'package:chovos_hayom/features/cycles/cycles_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_catalog.dart';
import '../support/localized_app.dart';
import '../support/memory_database.dart';

/// The Daf Yomi row's second line — the daf named in Hebrew, under a heading in
/// the reader's own language.
///
/// It was an ARB key, `cycleDafHebrew`, whose English value was
/// `"{sefer} · דף {unit}"` and whose Hebrew value was that same string. Two
/// things were wrong with it. One is invisible from the app: a message present
/// in both locales and identical in both passes the untranslated-locale gate
/// while being not a translation but a literal stored twice, and
/// `test/l10n/arb_guard_test.dart` is what now refuses it. The other is visible
/// on the screen and is what these tests are about — under a Hebrew locale the
/// heading above it *already says this*, because all 312 bundled catalog nodes
/// carry a `nameHebrew`, so the row printed the same three words twice.
///
/// The line is still right for an English reader, and still right for a Hebrew
/// reader whose sefer has not been linked to a catalog node, where the heading
/// is a transliteration. It is only the third case that was wrong, which is why
/// the condition is "does the heading already say it" rather than "is the reader
/// in Hebrew".
/// The **real** catalog, for the one test that needs the whole Bavli.
///
/// `fakeCatalog()` holds a single masechta, so a Daf Yomi position resolves to
/// nothing in it and the plan would be built from a refusal rather than from the
/// cycle. The other tests here want the tiny tree — a 3,000-node catalog makes
/// every one of them slower for no gain.
class _RealCatalogRepository implements CatalogRepository {
  static final Catalog catalog = JsonCatalogRepository.parse(
    File('assets/catalog/catalog.json').readAsStringSync(),
  );

  @override
  Future<Catalog> load() async => catalog;
}

void main() {
  /// A day on which the Bavli cycle is learning Maseches Shabbos.
  ///
  /// Searched for rather than written down. The fake catalog holds exactly one
  /// masechta, so the date has to land in it — and a Daf Yomi date is a fact
  /// about a 2,711-day cycle that began in 1923, not something worth asserting
  /// from memory. (The first guess here was three masechtos and five years out.)
  /// Reading it out of the same calendar the screen reads means this file cannot
  /// drift from the cycle, and the `expect` below is what fires if the search
  /// ever comes back empty rather than merely wrong.
  late final DateTime date;
  late final int daf;

  setUpAll(() {
    final bavli = CalendarCycle.all.first;
    DateTime? found;
    // Shabbos follows Berachos, so it is inside the first year of any cycle;
    // scanning two puts a whole cycle boundary inside the window.
    var probe = DateTime(2020, 1, 5, 9);
    for (var i = 0; i < 730 && found == null; i++) {
      final days = bavli.unitsOn(probe);
      if (days.length == 1 && days.single.sefer == 'Shabbos') found = probe;
      probe = probe.add(const Duration(days: 1));
    }

    expect(
      found,
      isNotNull,
      reason:
          'no day in two years of the Bavli cycle is in Shabbos, which '
          'means the cycle calculator changed under this test rather than '
          'this test being wrong about a date',
    );
    date = found!;

    final day = bavli.unitsOn(date).single;
    // Asserted rather than assumed: every expectation below reads "the heading
    // and the line under it say the same words", which is trivially true of two
    // strings that are both empty because the sefer never resolved to a node.
    expect(day.seferHebrew, 'שבת');
    daf = day.unit;
  });

  Widget screen({required Locale locale, required ProgressRepository repo}) =>
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(InMemoryPreferences()),
          catalogRepositoryProvider.overrideWithValue(FakeCatalogRepository()),
          progressRepositoryProvider.overrideWithValue(repo),
          clockProvider.overrideWithValue(() => date),
        ],
        child: localizedApp(home: const CyclesScreen(), locale: locale),
      );

  testWidgets('an English heading gets the Hebrew line beside it', (
    tester,
  ) async {
    await tester.pumpWidget(
      screen(locale: const Locale('en'), repo: memoryRepository()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Shabbos · daf $daf'), findsOneWidget);
    expect(find.text('שבת · דף $daf'), findsOneWidget);
  });

  testWidgets('a Hebrew heading does not get the same words underneath it', (
    tester,
  ) async {
    final repo = memoryRepository();
    // The bundled catalog names every node in Hebrew; the fake deliberately does
    // not, so the Hebrew name is supplied here the same way a user's override
    // supplies one. Without it a Hebrew reader's heading is a transliteration
    // and the Hebrew line is the only Hebrew on the row — which is the case
    // below.
    final node = (await FakeCatalogRepository().load()).byId(
      'shas.moed.shabbos',
    )!;
    await repo.addCustomNode('default', node.copyWith(nameHebrew: 'שבת'));

    await tester.pumpWidget(screen(locale: const Locale('he'), repo: repo));
    await tester.pumpAndSettle();

    // Exactly one. This is the assertion that fails on the pre-fix code, where
    // the heading and the line below it were the same string rendered twice.
    expect(find.text('שבת · דף $daf'), findsOneWidget);
    expect(find.text('Shabbos · daf $daf'), findsNothing);
  });

  testWidgets('logging a cycle unit writes a mark that belongs to no plan', (
    tester,
  ) async {
    // `R2` + step 3: the cycles screen makes **the same statement** as the day
    // sheet and the Today list — one write path — and the difference it keeps is
    // the plan id: a cycle is not a plan, so its mark counts for the learner and
    // for no plan. The day is the clock's, because a cycle row has no date of
    // its own to belong to.
    final repo = memoryRepository();
    await tester.pumpWidget(screen(locale: const Locale('en'), repo: repo));
    await tester.pumpAndSettle();

    // The log button's icon, not `byType(FilledButton)`: `FilledButton.icon`
    // builds a private subclass, and `byType` matches the runtime type exactly.
    final log = find.byIcon(Icons.check);
    await tester.ensureVisible(log);
    await tester.pumpAndSettle();
    await tester.tap(log);
    await tester.pumpAndSettle();

    final events = await repo.getEvents('default');
    expect(events, hasLength(1));
    final mark = events.single;
    expect(mark.action, EventAction.done);
    expect(mark.nodeId, 'shas.moed.shabbos');
    expect(mark.unitIndex, daf);
    expect(mark.planId, isNull, reason: 'a cycle is not a plan');
    expect(
      Day.of(mark.occurredAt),
      Day.of(date),
      reason: 'the tick belongs to the day it was made on',
    );
  });

  testWidgets('the cycle can become the plan that carries it (step 8)', (
    tester,
  ) async {
    // The cycle screen's job ends where the plan's begins: Daf Yomi is one item
    // over the whole Bavli that wraps, so making it a *plan* is the whole of the
    // conversion — and then the day sheet, the Today list and the target
    // reporting all work on it without knowing what a cycle is.
    final prefs = InMemoryPreferences();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(prefs),
          catalogRepositoryProvider.overrideWithValue(
            _RealCatalogRepository(),
          ),
          progressRepositoryProvider.overrideWithValue(memoryRepository()),
          clockProvider.overrideWithValue(() => date),
        ],
        child: localizedApp(home: const CyclesScreen(), locale: const Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('cycle-as-plan'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();

    final raw = prefs.getString(PrefKeys.scoped('default', PrefKeys.plans));
    expect(raw, isNotNull, reason: 'the plan was written to the profile');
    final plans = PlansConfig.fromJson(
      (jsonDecode(raw!) as Map).cast<String, dynamic>(),
    ).plans;
    final plan = plans.singleWhere((p) => p.id == DafYomiPlan.builtInId);
    expect(plan.items, hasLength(1));
    expect(plan.items.single.nodeId, 'shas');
    expect(plan.items.single.wrapsRange, isTrue);
    expect(
      plan.items.single.startUnit,
      DafYomiPlan.unitOf(
        _RealCatalogRepository.catalog,
        DafPosition(
          masechta: dafYomiBavliOn(date)!.masechta,
          daf: dafYomiBavliOn(date)!.daf,
        ),
      ),
      reason: 'the plan starts on the daf the cycle is on today',
    );
    // And the offer is gone, because the plan it would create exists.
    expect(find.byKey(const ValueKey('cycle-as-plan')), findsNothing);
  });

  testWidgets(
    'a Hebrew reader whose sefer is not named in Hebrew still gets it',
    (tester) async {
      // The heading falls back to the name the node has — "Shabbos" — so the
      // Hebrew line is carrying the only Hebrew on the row and must stay. A rule
      // written as "hide it under a Hebrew locale" would have deleted it here.
      await tester.pumpWidget(
        screen(locale: const Locale('he'), repo: memoryRepository()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Shabbos · דף $daf'), findsOneWidget);
      expect(find.text('שבת · דף $daf'), findsOneWidget);
    },
  );
}
