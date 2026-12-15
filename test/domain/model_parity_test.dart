import 'package:chovos_hayom/core/day.dart' as app_day;
import 'package:chovos_hayom/core/planner_dates.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart' as app;
import 'package:chovos_hayom/domain/entities/catalog_node.dart' as app;
import 'package:chovos_hayom/domain/entities/enums.dart' as app;
import 'package:chovos_hayom/domain/entities/learning_event.dart' as app;
import 'package:chovos_hayom/domain/entities/perek_map.dart' as app;
import 'package:chovos_hayom/domain/usecases/fold_log.dart' as app;
import 'package:chovos_hayom/domain/usecases/item_when.dart' as app;
import 'package:chovos_hayom/domain/usecases/learning_plan.dart' as app;
import 'package:chovos_hayom/domain/usecases/plan_ask.dart' as app;
import 'package:chovos_hayom/domain/usecases/recurrence.dart' as app;
import 'package:chovos_model/chovos_model.dart' as model;
import 'package:flutter_test/flutter_test.dart';

/// **What the app must keep answering when it adopts the package** (`comtai` #3).
///
/// `lib/` runs on its own domain model and `packages/chovos_model` is a second
/// implementation of the same rulings. One corner of the app already uses the package
/// — the day kinds, in `lib/application/day_kinds.dart` — and the rest does not, so
/// nothing compares the two over the question that matters most: what a plan asks
/// today. Two answers to that are reachable at once the moment adoption moves, which
/// is the class of defect this whole effort exists to end.
///
/// This file puts the **same scenario through both** and fails when they disagree.
/// It is a port's acceptance table, not a unit test: it pins the app's behaviour so
/// the adoption has a reference, and it names — rather than hides — the differences
/// that are *mappings* rather than bugs:
///
/// * **Unit numbering.** The app's units are the sefer's printed numbers (`daf 2` is
///   unit 2, via `unitOffset`); the package's are 1-based internal indices. For
///   Berachos, `unit = daf - 1`, and a perek map's starts move with it.
/// * **Weekday numbering.** This used to be the sharpest difference between the two:
///   the app stored `DateTime.weekday` (Sunday **7**) and the package read
///   `date.weekday` (Sunday **0**), so every other day agreed and a copied constant
///   would have moved every Sunday row to Monday without a symptom. It is now one
///   numbering in both — `DateTime`'s — and the check below is what keeps it that way.
void main() {
  // Wednesday 2026-03-11, and the week around it, so a weekday row and a plain day
  // are both in the window.
  final wednesday = app_day.Day.of(DateTime.utc(2026, 3, 11));
  final week = [for (var i = 0; i < 7; i++) wednesday + i];

  // ---------------------------------------------------------------------------
  // The sefer, in both models.
  // ---------------------------------------------------------------------------

  /// Berachos: printed dapim 2..64, perakim starting at 2, 13, 17, 26 (a prefix of
  /// the real `perakim.json` list, which is in printed refs).
  const startsPrinted = [2, 13, 17, 26];
  const firstDaf = 2;
  const dafCount = 63;

  final appCatalog = app.Catalog(const [
    app.CatalogNode(
      id: 'berachos',
      parentId: null,
      name: 'Berachos',
      kind: app.NodeKind.leaf,
      unitLabel: app.UnitLabel.daf,
      unitCount: dafCount,
      unitOffset: firstDaf,
    ),
  ]);

  final appPerekMap = app.PerekMap(
    node: appCatalog.byId('berachos')!,
    starts: startsPrinted,
  );

  /// **The same sefer, indexed from 1** — the mapping this file exists to name.
  ///
  /// `unit = daf - 1`, so the last daf 64 is unit 63, and each perek start loses one
  /// with it. A port that kept `startsPrinted` here would put every perek boundary one
  /// daf late.
  final sefers = model.SeferIndex([
    model.Sefer(
      id: 'berachos',
      name: 'Berachos',
      unitName: 'daf',
      unitCount: dafCount,
      groupingName: 'perek',
      grouping: model.UnitMap([for (final s in startsPrinted) s - firstDaf + 1]),
    ),
  ]);

  // ---------------------------------------------------------------------------
  // The scenarios.
  // ---------------------------------------------------------------------------

  /// The app's plan: one item over the sefer, a rate, and whatever table is given.
  app.LearningPlan appPlan({
    int unitsPerDay = 7,
    app.WhenTable when = app.WhenTable.empty,
    String? until,
  }) => app.LearningPlan(
    id: 'p',
    name: 'Berachos',
    unitsPerDay: unitsPerDay,
    until: until,
    when: when,
    assignments: const [app.PlanAssignment(id: 'a', rule: app.DailyRule())],
    items: const [app.PlanItem(id: 'i1', nodeId: 'berachos')],
  );

  /// The package's plan: the same item, and rows instead of fields.
  model.Plan packagePlan(List<model.Row> rows) => model.Plan(
    id: 'p',
    name: 'Berachos',
    items: [
      model.Item(
        id: 'i1',
        scope: const model.NodeScope(seferId: 'berachos', startUnit: 1, endUnit: dafCount),
        pacing: const model.AmountPerDay(7),
      ),
    ],
    rows: rows,
  );

  model.Row plainRow(int units, {String id = 'r1'}) => model.Row(
    id: id,
    itemId: 'i1',
    when: const model.AnyDay(),
    op: model.RowOp.set,
    from: const model.Day(0),
    amount: model.CountAmount(units),
  );

  /// Dapim done on the day before the first day asked about, so both models read the
  /// same position: printed daf `2..last` in the app, `1..last-1` in the package.
  app.LogFold appLog(int throughPrintedDaf) => app.FoldLog.fold([
    for (var daf = firstDaf; daf <= throughPrintedDaf; daf++)
      app.LearningEvent(
        id: 'e$daf',
        profileId: 'me',
        nodeId: 'berachos',
        unitIndex: daf,
        action: app.EventAction.done,
        occurredAt: (wednesday - 1).midnight,
        loggedAt: (wednesday - 1).midnight,
        planId: 'p',
      ),
  ]);

  model.Log packageLog(int throughPrintedDaf) => model.Log([
    for (var daf = firstDaf; daf <= throughPrintedDaf; daf++)
      model.Mark(
        id: 'e$daf',
        seq: daf,
        seferId: 'berachos',
        unit: daf - firstDaf + 1,
        day: model.Day(wednesday.ordinal - 1),
        kind: model.MarkKind.done,
        planId: 'p',
      ),
  ]);

  int packageAsk(model.Plan plan, model.Day day, model.Log log) {
    final ask = model.askFor(
      plan: plan,
      item: plan.items.single,
      day: day,
      kinds: const model.DayKinds([]),
      log: log,
      sefers: sefers,
      plans: model.PlanIndex([plan]),
      withSpillover: false,
    );
    return switch (ask) {
      model.AskCount(:final units) => units,
      model.AskNone() => 0,
    };
  }

  int appAsk(app.LearningPlan plan, app_day.Day day, app.LogFold fold) =>
      app.PlanAsk.amountFor(
        plan: plan,
        day: day,
        info: dayInfoFor(day),
        catalog: appCatalog,
        fold: fold,
        perakim: (id) => id == 'berachos' ? appPerekMap : null,
      );

  // ---------------------------------------------------------------------------

  test('a plain rate is the same number in both models, every day of a week', () {
    // Seven a day, said as `unitsPerDay` in the app and as an `AnyDay` row in the
    // package — the two ways the same ruling reaches a rate.
    final fold = app.FoldLog.fold(const []);
    final log = model.Log(const []);
    for (final day in week) {
      expect(
        appAsk(appPlan(), day, fold),
        packageAsk(packagePlan([plainRow(7)]), model.Day(day.ordinal), log),
        reason: 'on $day',
      );
    }
  });

  test('a weekday row fires the same day in both, and Sunday is the trap', () {
    final fold = app.FoldLog.fold(const []);
    final log = model.Log(const []);

    // Wednesday: `DateTime.wednesday` is 3 and the package's Sunday-based numbering
    // also puts Wednesday at 3, so the two agree without a mapping.
    final appWed = appPlan(
      when: const app.WhenTable([
        app.WhenRow(kind: app.WhenKind.weekday, amount: 3, weekday: DateTime.wednesday),
      ]),
    );
    final pkgWed = packagePlan([
      model.Row(
        id: 'r1',
        itemId: 'i1',
        when: const model.OnWeekday(3),
        op: model.RowOp.set,
        from: const model.Day(0),
        amount: const model.CountAmount(3),
      ),
    ]);
    expect(appAsk(appWed, wednesday, fold), 3);
    expect(packageAsk(pkgWed, model.Day(wednesday.ordinal), log), 3);

    // **Sunday is the day the two numberings disagreed about**, so it is the one that
    // has to be checked: both now say 7, which is `DateTime.sunday` and what every
    // stored Sunday row in the app already means.
    final sunday = wednesday + 4;
    expect(sunday.weekday, DateTime.sunday);
    expect(
      model.Day(sunday.ordinal).weekday,
      DateTime.sunday,
      reason: 'one numbering in both, and it is DateTime\'s',
    );
    final appSun = appPlan(
      when: const app.WhenTable([
        app.WhenRow(kind: app.WhenKind.weekday, amount: 4, weekday: DateTime.sunday),
      ]),
    );
    final pkgSun = packagePlan([
      model.Row(
        id: 'r1',
        itemId: 'i1',
        when: const model.OnWeekday(DateTime.sunday),
        op: model.RowOp.set,
        from: const model.Day(0),
        amount: const model.CountAmount(4),
      ),
    ]);
    expect(appAsk(appSun, sunday, fold), 4);
    expect(packageAsk(pkgSun, model.Day(sunday.ordinal), log), 4);
  });

  group('a step´s own row is the ask in both models (R3)', () {
    // The adoption's second step is that the app stops reading the plan's rate where
    // its step has spoken. The package could always do this — its rows belong to items
    // and there is no plan-level table — so this is the case that says the two now
    // answer the same question the same way.
    test('a Friday row on the step beats the plan rate', () {
      final friday = wednesday + 2;
      expect(friday.weekday, DateTime.friday);

      const appFriday = app.LearningPlan(
        id: 'p',
        name: 'Berachos',
        unitsPerDay: 7,
        assignments: [app.PlanAssignment(id: 'a', rule: app.DailyRule())],
        items: [
          app.PlanItem(
            id: 'i1',
            nodeId: 'berachos',
            when: app.WhenTable([
              app.WhenRow(
                kind: app.WhenKind.weekday,
                amount: 2,
                weekday: DateTime.friday,
              ),
            ]),
          ),
        ],
      );
      expect(
        appAsk(appFriday, friday, app.FoldLog.fold(const [])),
        2,
        reason: 'the step in hand answers first',
      );

      final packageFriday = packagePlan([
        model.Row(
          id: 'r1',
          itemId: 'i1',
          when: const model.OnWeekday(DateTime.friday),
          op: model.RowOp.set,
          from: const model.Day(0),
          amount: const model.CountAmount(2),
        ),
      ]);
      expect(
        packageAsk(packageFriday, model.Day(friday.ordinal), model.Log.empty),
        2,
      );
    });
  });

  group('a boundary asks the rest of the perek in both', () {
    // Dapim 2..12 done the day before, so the learner is on 13 — the start of perek
    // 2, which runs 13..16 in the app and 1..4 in the package's numbering. Four
    // either way, which is the point: the *number* survives the renumbering, and a
    // port that moved the map but not the marks (or the reverse) would say three.
    test('from the start of a perek', () {
      expect(appAsk(appPlan(until: 'perek'), wednesday, appLog(12)), 4);
      expect(
        packageAsk(
          packagePlan([
            model.Row(
              id: 'r1',
              itemId: 'i1',
              when: const model.AnyDay(),
              op: model.RowOp.set,
              from: const model.Day(0),
              amount: const model.BoundaryAmount('perek'),
            ),
          ]),
          model.Day(wednesday.ordinal),
          packageLog(12),
        ),
        4,
      );
    });

    test('and from the first daf of the sefer', () {
      // Nothing done: the app asks perek 1 (2..12) = eleven, the package asks
      // perek 1 (1..11) = eleven.
      expect(appAsk(appPlan(until: 'perek'), wednesday, appLog(1)), 11);
      expect(
        packageAsk(
          packagePlan([
            model.Row(
              id: 'r1',
              itemId: 'i1',
              when: const model.AnyDay(),
              op: model.RowOp.set,
              from: const model.Day(0),
              amount: const model.BoundaryAmount('perek'),
            ),
          ]),
          model.Day(wednesday.ordinal),
          packageLog(1),
        ),
        11,
      );
    });
  });
}
