// A dependency-free conformance run for the schedule model.
//
// This is the file a port must satisfy: it walks the rulings in docs/SCHEDULE-MODEL.md and asserts
// the behaviour they promise. It is deliberately not `package:test` so it runs with nothing but the
// SDK (`dart run tool/self_check.dart`), which is also what makes `chv check` trivial.
import 'dart:io';

import 'package:chovos_model/chovos_model.dart';

import 'conformance.dart';

int _checks = 0;
int _failures = 0;

void check(String name, bool Function() body) {
  _checks++;
  try {
    if (body()) {
      stdout.writeln('  ok   $name');
    } else {
      _failures++;
      stderr.writeln('  FAIL $name');
    }
  } on Object catch (e, st) {
    _failures++;
    stderr.writeln(
      '  THROW $name\n        $e\n        ${st.toString().split('\n').take(3).join('\n        ')}',
    );
  }
}

void eq(String name, Object? actual, Object? expected) =>
    check('$name == $expected', () => actual == expected);

void eqList(String name, List<Object?> actual, List<Object?> expected) => check(
  '$name == $expected',
  () =>
      actual.length == expected.length &&
      Iterable<int>.generate(
        actual.length,
      ).every((i) => actual[i] == expected[i]),
);

void eqSet(String name, Set<Object?> actual, Set<Object?> expected) => check(
  '$name == $expected',
  () => actual.length == expected.length && actual.every(expected.contains),
);

void throws(String name, void Function() body) {
  _checks++;
  try {
    body();
    _failures++;
    stderr.writeln('  FAIL $name (did not throw)');
  } on Object {
    stdout.writeln('  ok   $name throws');
  }
}

void section(String name) => stdout.writeln('\n$name');

// --- fixtures ---------------------------------------------------------------------------------

Sefer bavaBasra() => Sefer(
  id: 'bavaBasraShas',
  name: 'Bava Basra',
  unitName: 'amud',
  unitCount: 126,
  groupingName: 'perek',
  grouping: UnitMap(const [1, 13, 25, 41, 57, 73, 89, 101, 117, 125]),
);

Sefer sukkah() =>
    Sefer(id: 'sukkahShas', name: 'Sukkah', unitName: 'amud', unitCount: 66);

Sefer berachosShas() => Sefer(
  id: 'berachosShas',
  name: 'Berachos',
  unitName: 'amud',
  unitCount: 126,
);

Sefer berachosMishnayos() =>
    Sefer(id: 'berachos', name: 'Berachos', unitName: 'perek', unitCount: 9);

final Day jan21 = Day.parse('2026-01-21');
final Day jan24 = Day.parse('2026-01-24'); // Shabbos
final Day jan04 = Day.parse('2026-01-04');

Plan zmanPlan() => Plan(
  id: 'zman',
  name: 'Zman — Bava Basra',
  pacing: FinishBy(Day.parse('2026-02-02')),
  spillover: Spillover.ignore,
  items: [
    Item(
      id: 'i1',
      scope: const NodeScope(
        seferId: 'bavaBasraShas',
        startUnit: 87,
        endUnit: 126,
      ),
      pacing: FinishBy(Day.parse('2026-01-05')),
    ),
    Item(
      id: 'i2',
      scope: const NodeScope(seferId: 'sukkahShas', startUnit: 1, endUnit: 66),
    ),
    Item(
      id: 'i3',
      scope: const ReviewScope(ofPlanId: 'zman', windows: [7, 30]),
    ),
  ],
  rows: [
    Row(
      id: 'r1',
      itemId: 'i1',
      when: const AnyDay(),
      amount: const CountAmount(4),
      op: RowOp.set,
      from: Day.parse('2025-11-24'),
    ),
    Row(
      id: 'r2',
      itemId: 'i1',
      when: const OnWeekday(6),
      amount: const CountAmount(0),
      op: RowOp.set,
      from: Day.parse('2025-11-24'),
    ),
    Row(
      id: 'r3',
      itemId: 'i1',
      when: const OnDayKind('k1'),
      amount: const CountAmount(2),
      op: RowOp.set,
      from: Day.parse('2025-11-24'),
    ),
    Row(
      id: 'r4',
      itemId: 'i2',
      when: const AnyDay(),
      amount: const CountAmount(2),
      op: RowOp.set,
      from: Day.parse('2026-01-06'),
    ),
    Row(
      id: 'r5',
      itemId: 'i3',
      when: const OnWeekday(6),
      op: RowOp.set,
      from: Day.parse('2025-11-24'),
    ),
    Row(
      id: 'r6',
      itemId: 'i1',
      when: OnDate(Day.parse('2025-12-31')),
      amount: const CountAmount(1),
      op: RowOp.add,
      from: Day.parse('2025-12-31'),
      to: Day.parse('2025-12-31'),
      adjustment: true,
    ),
  ],
);

DayKinds kinds() => DayKinds([
  DayKindAssignment(
    kindId: 'k1',
    from: Day.parse('2026-01-20'),
    to: Day.parse('2026-01-27'),
  ),
]);

KindTable kindTable() => KindTable([
  const Kind(id: 'k1', name: 'Bein hazmanim', target: KindTarget.day),
]);

/// Six units of the plan, learned on 4 January (20 days before the Shabbos we ask about).
Log logWithSix() => Log([
  for (var u = 87; u <= 92; u++)
    Mark(
      id: 'm$u',
      seq: u,
      seferId: 'bavaBasraShas',
      unit: u,
      day: jan04,
      kind: MarkKind.done,
      planId: 'zman',
    ),
]);

Ask askDay(
  Plan plan,
  String itemId,
  Day day, {
  Log? log,
  DayKinds? dk,
  List<Plan>? all,
  HebrewDate? hebrew,
}) {
  final l = log ?? Log.empty;
  return askFor(
    plan: plan,
    item: plan.itemById(itemId)!,
    day: day,
    kinds: dk ?? kinds(),
    hebrewDate: hebrew,
    log: l,
    sefers: SeferIndex([bavaBasra(), sukkah(), berachosMishnayos()]),
    plans: PlanIndex(all ?? [plan]),
  );
}

int askUnits(Ask ask) => ask is AskCount ? ask.units : -1;

void main() {
  section('day');
  eq('2026-01-24 is Shabbos', jan24.weekday, 6);
  eq('20 days between 04 and 24 Jan', jan24.daysBetween(jan04), 20);
  eq('parse/format round trip', Day.parse(jan21.toString()), jan21);
  // **`DateTime`'s numbering, not a Sunday-zero convention.** Every picker and every
  // stored weekday row in the app already speaks `DateTime.monday`..`DateTime.sunday`,
  // so a day numbered any other way would need a translation at one boundary and a
  // silent off-by-one at the other.
  eq('Sunday is 7', Day.parse('2026-01-25').weekday, 7);
  eq('midnight is local, date is UTC', Day.parse('2026-01-25').midnight.isUtc, false);
  eq('and both are the same calendar fields', Day.parse('2026-01-25').midnight.day, 25);
  eq('contains its own midnight', Day.parse('2026-01-25').contains(Day.parse('2026-01-25').midnight), true);
  eq('a day plus n', Day.parse('2026-01-24') + 7, Day.parse('2026-01-31'));
  eq('and minus n', Day.parse('2026-01-24') - 7, Day.parse('2026-01-17'));
  eq('addDays goes back', Day.parse('2026-01-24').addDays(-7), Day.parse('2026-01-17'));

  section('units (R18)');
  final bb = bavaBasra();
  eq('amud 87 is daf 44', bb.dafOf(87), 44);
  eq('amud 88 is daf 44', bb.dafOf(88), 44);
  eq('daf 44 is amud 87..88', bb.primaryRangeOfDaf(44), (87, 88));
  eq('amud 93 sits in perek 7', bb.grouping!.ofUnit(93), 7);
  eq('perek 7 ends at amud 100', bb.grouping!.lastOf(7, 126), 100);
  eq('boundary remaining from 93', bb.boundaryRemaining('perek', 93), 8);
  eq(
    'daf boundary from amud 93 is the rest of the daf',
    bb.boundaryRemaining('daf', 93),
    2,
  );
  eq('mishnayos unit is perek', berachosMishnayos().unitCount, 9);
  throws('a map not starting at 1', () => UnitMap(const [2, 5]));
  throws('a map that does not ascend', () => UnitMap(const [1, 1]));
  throws('a map past the count', () => UnitMap(const [1, 200]).validate(126));
  throws('a daf from a perek-only sefer', () => berachosMishnayos().dafOf(1));

  // **A sefer's `unitName` is the scheme its stored units are in** (`F12`), not a label over them. A
  // daf-primary sefer answers its own unit and invents no conversion; converting the bundled Shas to
  // amudim would re-interpret every mark already written against it, which is why the scheme lives on
  // the sefer and `dafOf` only ever widens a *finer* primary to a coarser word.
  final bavliDapim = Sefer(
    id: 'berachos-daf',
    name: 'Berachos',
    unitName: 'daf',
    unitCount: 63,
  );
  eq('a daf-primary sefer is its own daf', bavliDapim.dafOf(24), 24);
  eq('and one daf is one unit of it', bavliDapim.primaryRangeOfDaf(24), (
    24,
    24,
  ));
  throws(
    'a perek-only sefer has no daf to show',
    () => berachosMishnayos().primaryRangeOfDaf(3),
  );

  section('ask (R3, R4, R14, R15, R25)');
  final plan = zmanPlan();
  eq(
    'bein hazmanim asks 2 (not the base 4)',
    askUnits(askDay(plan, 'i1', jan21)),
    2,
  );
  final winner = askDay(plan, 'i1', jan21) as AskCount;
  eq('the day names the row that decided', winner.byRow, 'r3');
  eq(
    'Shabbos asks nothing, and that is 0 not none',
    askUnits(askDay(plan, 'i1', jan24)),
    0,
  );
  eq(
    'a later item waits its turn',
    askDay(plan, 'i2', jan21),
    const AskNone('waiting for an earlier item'),
  );
  check(
    'a review does not run on a Wednesday',
    () => askDay(plan, 'i3', jan21) is AskNone,
  );

  // A scope with nothing left asks nothing. Without the rule the position has nowhere to point, so
  // it falls back to the scope's start and the plan asks for a day's work that does not exist.
  final finishable = Plan(
    id: 'pf',
    name: 'finish',
    items: [
      Item(id: 'i1', scope: NodeScope(seferId: 'berachos')),
    ],
    rows: [
      Row(
        id: 'r1',
        itemId: 'i1',
        when: const AnyDay(),
        op: RowOp.set,
        from: const Day(0),
        amount: const CountAmount(3),
      ),
    ],
  );
  final nearlyDone = Log([
    for (var unit = 1; unit <= 9; unit++)
      Mark(
        id: 'm$unit',
        seq: unit,
        seferId: 'berachos',
        unit: unit,
        day: const Day(20000),
        kind: MarkKind.done,
        planId: 'pf',
      ),
  ]);
  eq(
    'the last day of a scope still asks its rate',
    askUnits(
      askFor(
        plan: finishable,
        item: finishable.items.first,
        day: const Day(20000),
        kinds: DayKinds(const []),
        log: nearlyDone,
        sefers: SeferIndex([bavaBasra(), sukkah(), berachosMishnayos()]),
        plans: PlanIndex([finishable]),
        withSpillover: false,
      ),
    ),
    3,
  );
  eq(
    'the day after a scope is finished asks nothing',
    askFor(
      plan: finishable,
      item: finishable.items.first,
      day: const Day(20001),
      kinds: DayKinds(const []),
      log: nearlyDone,
      sefers: SeferIndex([bavaBasra(), sukkah(), berachosMishnayos()]),
      plans: PlanIndex([finishable]),
      withSpillover: false,
    ).toString(),
    // `Ask` carries no `==`, so the reason is compared as the words it prints.
    const AskNone('scope finished').toString(),
  );

  final withDate = Plan(
    id: 'p2',
    name: 'precedence',
    items: [
      Item(
        id: 'a',
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 1,
          endUnit: 10,
        ),
      ),
    ],
    rows: [
      Row(
        id: 'x1',
        itemId: 'a',
        when: const AnyDay(),
        amount: const CountAmount(1),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
      ),
      Row(
        id: 'x2',
        itemId: 'a',
        when: const OnDayKind('k1'),
        amount: const CountAmount(2),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
      ),
      Row(
        id: 'x3',
        itemId: 'a',
        when: const OnWeekday(3),
        amount: const CountAmount(3),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
      ),
      Row(
        id: 'x4',
        itemId: 'a',
        when: OnDate(jan21),
        amount: const CountAmount(4),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
      ),
    ],
  );
  eq('date beats daytype (4 > 2)', askUnits(askDay(withDate, 'a', jan21)), 4);

  section('a recurring day that is not a weekday (S5, R15)');
  /// A plan whose only row is [when], so the answer is that row or nothing.
  Plan onlyRow(When when) => Plan(
        id: 'p3',
        name: 'recurring',
        items: [Item(id: 'a', scope: const NodeScope(seferId: 'bavaBasraShas'))],
        rows: [
          Row(
            id: 'r',
            itemId: 'a',
            when: when,
            op: RowOp.set,
            from: const Day(0),
            amount: const CountAmount(3),
          ),
        ],
      );

  final monthly = onlyRow(const OnDayOfMonth(15));
  eq(
    'the 15th of the month asks',
    askUnits(askDay(monthly, 'a', Day.parse('2026-01-15'))),
    3,
  );
  eq(
    'and the 14th does not',
    askDay(monthly, 'a', Day.parse('2026-01-14')),
    const AskNone('not scheduled'),
  );
  eq(
    'a month too short simply has no such day',
    askDay(monthly, 'a', Day.parse('2026-02-28')),
    const AskNone('not scheduled'),
  );
  eq(
    'the rule survives JSON',
    // Compared as text: `When` is a value only by its fields, and these classes do not
    // carry `==` — the check is that the *kind and number* survived the file.
    Row.fromJson(monthly.rows.single.toJson()).when.toString(),
    const OnDayOfMonth(15).toString(),
  );

  // **The Hebrew calendar is supplied**, never known: the model has no calendar (`R15`).
  final adar15 = onlyRow(const OnHebrewDay(15, month: 6));
  HebrewDate adar = (Day _) => (day: 15, month: 6);
  eq(
    'the 15th of Adar asks when the caller says it is',
    askUnits(askDay(adar15, 'a', jan21, hebrew: adar)),
    3,
  );
  eq(
    'and asks nothing when the caller dates it otherwise',
    askDay(adar15, 'a', jan21, hebrew: (Day _) => (day: 15, month: 7)),
    const AskNone('not scheduled'),
  );
  eq(
    'and nothing at all without a calendar, rather than a guess',
    askDay(adar15, 'a', jan21),
    const AskNone('not scheduled'),
  );
  eq(
    'the Hebrew rule survives JSON',
    Row.fromJson(adar15.rows.single.toJson()).when.toString(),
    const OnHebrewDay(15, month: 6).toString(),
  );

  section('a step can carry a label (display only)');
  final labelled = Plan(
    id: 'p4',
    name: 'labels',
    items: [
      Item(
        id: 'a',
        label: 'Yoma',
        scope: const NodeScope(seferId: 'bavaBasraShas'),
      ),
    ],
    rows: [
      Row(
        id: 'r',
        itemId: 'a',
        when: const AnyDay(),
        op: RowOp.set,
        from: const Day(0),
        amount: const CountAmount(1),
      ),
    ],
  );
  eq('a label survives JSON', Item.fromJson(labelled.items.single.toJson()).label, 'Yoma');
  eq(
    'and the ask does not depend on it',
    askUnits(askDay(labelled, 'a', jan21)),
    1,
  );
  eq(
    'daytype beats weekday (2 > 1)',
    askUnits(askDay(withDate, 'a', jan21.addDays(-1))),
    2,
  );
  eq(
    'weekday beats any',
    askUnits(askDay(withDate, 'a', Day.parse('2026-01-28'))),
    3,
  );
  eq(
    'nothing scheduled is none, not zero',
    askUnits(askDay(plan, 'i2', Day.parse('2025-12-01'))),
    -1,
  );

  final withAdd = Plan(
    id: 'p3',
    name: 'add',
    items: [
      Item(
        id: 'a',
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 1,
          endUnit: 10,
        ),
      ),
    ],
    rows: [
      Row(
        id: 'y1',
        itemId: 'a',
        when: const AnyDay(),
        amount: const CountAmount(2),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
      ),
      Row(
        id: 'y2',
        itemId: 'a',
        when: const OnDayKind('k1'),
        amount: const CountAmount(1),
        op: RowOp.add,
        from: Day.parse('2026-01-01'),
      ),
    ],
  );
  eq(
    'add sums onto the winner (2+1)',
    askUnits(askDay(withAdd, 'a', jan21)),
    3,
  );

  final withBoundary = Plan(
    id: 'p4',
    name: 'boundary',
    items: [
      Item(
        id: 'a',
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 1,
          endUnit: 126,
        ),
      ),
    ],
    rows: [
      Row(
        id: 'z1',
        itemId: 'a',
        when: const AnyDay(),
        amount: const BoundaryAmount('perek'),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
      ),
    ],
  );
  eq(
    'a perek a day is the rest of the perek',
    askUnits(askDay(withBoundary, 'a', jan21)),
    12,
  );

  // **The day's ask is a fact about that morning** (`R9`, `R26`). Read with the day's own marks
  // already applied, the same day answers a smaller number as the learner works — a plan that
  // asked 12 at breakfast would ask 9 at lunch, and the row the user is looking at would shrink
  // under the finger that is ticking it.
  final partDone = Log([
    for (var unit = 1; unit <= 4; unit++)
      Mark(
        id: 'b$unit',
        seq: unit,
        seferId: 'bavaBasraShas',
        unit: unit,
        day: jan21,
        kind: MarkKind.done,
        planId: 'p4',
      ),
  ]);
  final breakfast = askFor(
    plan: withBoundary,
    item: withBoundary.itemById('a')!,
    day: jan21,
    kinds: kinds(),
    log: Log.empty,
    sefers: SeferIndex([bavaBasra()]),
    plans: PlanIndex([withBoundary]),
  );
  final lunch = askFor(
    plan: withBoundary,
    item: withBoundary.itemById('a')!,
    day: jan21,
    kinds: kinds(),
    log: partDone,
    sefers: SeferIndex([bavaBasra()]),
    plans: PlanIndex([withBoundary]),
  );
  eq('four dapim done today do not shrink today', askUnits(lunch), askUnits(breakfast));
  eq(
    'and tomorrow moves on by what the day actually left',
    askUnits(
      askFor(
        plan: withBoundary,
        item: withBoundary.itemById('a')!,
        day: jan21.addDays(1),
        kinds: kinds(),
        log: partDone,
        sefers: SeferIndex([bavaBasra()]),
        plans: PlanIndex([withBoundary]),
      ),
    ),
    8,
  );

  section('review (R5, R20, R21)');
  final reviewItem = plan.itemById('i3')!;
  final due24 = askFor(
    plan: plan,
    item: reviewItem,
    day: jan24,
    kinds: kinds(),
    log: logWithSix(),
    sefers: SeferIndex([bavaBasra()]),
    plans: PlanIndex([plan]),
  );
  eq('six units 20 days old are due', askUnits(due24), 6);
  final jan10 = Day.parse('2026-01-10'); // the next Shabbos
  eq(
    'six days old is not due yet',
    reviewDue(
      ofPlanId: 'zman',
      log: logWithSix(),
      day: jan10,
      windows: const [7, 30],
    ).length,
    0,
  );
  final reviewed = logWithSix().append(
    Mark(
      id: 'mr',
      seq: 999,
      seferId: 'bavaBasraShas',
      unit: 87,
      day: jan24,
      kind: MarkKind.reviewed,
      planId: 'zman',
    ),
  );
  eq(
    'a review restarts the clock: the reviewed unit is not 30-due at 20 days',
    reviewDue(
      ofPlanId: 'zman',
      log: reviewed,
      day: jan24.addDays(20),
      windows: const [30],
    ).length,
    5,
  );
  eq(
    'but the same unit is 7-due again',
    reviewDue(
      ofPlanId: 'zman',
      log: reviewed,
      day: jan24.addDays(8),
      windows: const [7],
    ).length,
    6,
  );
  throws(
    'a review row cannot carry an amount',
    () => Plan(
      id: 'bad',
      name: 'bad',
      items: [
        Item(
          id: 'i',
          scope: const ReviewScope(ofPlanId: 'x', windows: [7]),
        ),
      ],
      rows: [
        Row(
          id: 'q',
          itemId: 'i',
          when: const AnyDay(),
          amount: const CountAmount(1),
          op: RowOp.set,
          from: jan21,
        ),
      ],
    ),
  );

  section('the log\'s own arithmetic (a pass, a date, a due unit)');
  // These four rules were each wrong in a different way, and each was found by comparing the app's
  // fold with this one rather than by reading it: a `passes` that counted reviews, a learned-date
  // that outlived its tick, an `isDone` that ignored layers, and a review that stayed due after the
  // unit was withdrawn.
  Mark arithmeticMark(
    String id,
    int seq,
    MarkKind kind, {
    Day day = const Day(20000),
    List<String> layers = const ['main'],
    String? planId,
  }) => Mark(
    id: id,
    seq: seq,
    seferId: 'berachosShas',
    unit: 4,
    day: day,
    kind: kind,
    layers: layers,
    planId: planId,
  );
  final withReview = Log([
    arithmeticMark('a1', 1, MarkKind.done, planId: 'p1'),
    arithmeticMark('a2', 2, MarkKind.reviewed, day: const Day(20010), planId: 'p1'),
  ]);
  eq('a review is not a pass', withReview.passes('berachosShas', 4), 1);
  eq(
    'but it does restart the clock',
    withReview.lastLearningDay('berachosShas', 4),
    const Day(20010),
  );
  eq(
    'and it does not move the day it was learned',
    withReview.lastDoneDay('berachosShas', 4),
    const Day(20000),
  );
  final untick = Log([
    arithmeticMark('b1', 1, MarkKind.done, planId: 'p1'),
    arithmeticMark('b2', 2, MarkKind.undone, planId: 'p1'),
  ]);
  eq('an un-tick takes its pass back', untick.passes('berachosShas', 4), 0);
  check('and un-learns the unit', () => !untick.isDone('berachosShas', 4));
  eq('with no learned day left behind', untick.lastDoneDay('berachosShas', 4), null);
  final otherLayer = Log([
    arithmeticMark('c1', 1, MarkKind.done, layers: const ['main', 'rashi'], planId: 'p1'),
    arithmeticMark('c2', 2, MarkKind.undone, layers: const ['rashi'], planId: 'p1'),
  ]);
  check(
    'un-ticking a mefarshim leaves the unit learned',
    () => otherLayer.isDone('berachosShas', 4),
  );
  check(
    'and still the plan\'s',
    () => otherLayer.isDoneFor('p1', 'berachosShas', 4),
  );
  eq(
    'and its pass comes off with the layer from the plan that took it back',
    otherLayer.passesFor('p1', 'berachosShas', 4),
    0,
  );
  // A unit un-learned later than it was learned: the whole-log count keeps the day, the plan's is
  // wiped — the work was recorded, but the plan's claim on it is gone.
  final withdrawn = Log([
    arithmeticMark('d1', 1, MarkKind.done, planId: 'p1'),
    arithmeticMark('d2', 2, MarkKind.undone, day: const Day(20005), planId: 'p1'),
    arithmeticMark('d3', 3, MarkKind.done, day: const Day(20006), planId: 'p1'),
  ]);
  eq('the plan counts only what it still holds', withdrawn.passesFor('p1', 'berachosShas', 4), 1);
  eq('the log counts both days it was recorded', withdrawn.passes('berachosShas', 4), 2);
  eq(
    // `List ==` is identity, so the *length* is what is compared.
    'an un-learned unit is not due for review',
    reviewDue(
      ofPlanId: 'p1',
      log: untick,
      day: const Day(20060),
      windows: const [7],
    ).length,
    0,
  );

  section('layers, batches and the log\'s JSON');
  Mark layerMark(String id, int seq, MarkKind kind, List<String> layers, {String? batch}) =>
      Mark(
        id: id,
        seq: seq,
        seferId: 'bavaBasraShas',
        unit: 93,
        day: jan21,
        kind: kind,
        layers: layers,
        batchId: batch,
      );
  final layered = Log([
    layerMark('l1', 1, MarkKind.done, const ['main', 'rashi']),
    layerMark('l2', 2, MarkKind.undone, const ['rashi']),
  ]);
  // **Compared as sorted text, not as collections**: `Set ==` is identity in Dart, so a
  // check that compared two sets would fail on two equal ones.
  String joined(Iterable<String> xs) => (xs.toList()..sort()).join(',');
  eq(
    'the text is still learned',
    joined(layered.completedLayers('bavaBasraShas', 93)),
    'main',
  );
  check(
    'the unit is not learned *for the plan* by a manual mark',
    () => !layered.isDoneFor('zman', 'bavaBasraShas', 93),
  );
  eq(
    'the text alone is what the grid fills',
    joined(layered.completedLayersIn('bavaBasraShas')[93] ?? const []),
    'main',
  );
  final withTosafos = layered.append(
    layerMark('l3', 3, MarkKind.done, const ['tosafos'], batch: 'b1'),
  );
  eq(
    'a second layer adds to the first',
    joined(withTosafos.completedLayers('bavaBasraShas', 93)),
    'main,tosafos',
  );
  eq(
    'a mark with no layers key reads as the text, so old files stay complete',
    Mark.fromJson({
      'id': 'm',
      'seq': 1,
      'seferId': 'bavaBasraShas',
      'unit': 93,
      'day': jan21.toString(),
      'kind': 'done',
    }).layers.length,
    1,
  );
  final batchRoundTrip = Mark.fromJson(withTosafos.marks.last.toJson());
  eq('a batch id survives JSON', batchRoundTrip.batchId, 'b1');
  eq('and the layers do', joined(batchRoundTrip.layers), 'tosafos');
  eq(
    'a plain mark writes no layers key at all',
    Log([layerMark('l4', 4, MarkKind.done, const ['main'])]).marks.single.toJson().containsKey('layers'),
    false,
  );

  section('ledger and provenance (R2, R9, R13)');
  final ledger = DayLedger.build(
    plan: plan,
    day: jan21,
    kinds: kinds(),
    log: logWithSix(),
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    plans: PlanIndex([plan]),
  );
  eq('two units asked', ledger.totalAsked, 2);
  eq('nothing done for the plan today', ledger.totalDone, 0);
  eq('the ledger starts where the plan holds', ledger.itemsFirstUnit, 93);

  final manual = logWithSix().append(
    Mark(
      id: 'mm',
      seq: 1000,
      seferId: 'bavaBasraShas',
      unit: 93,
      day: jan21,
      kind: MarkKind.done,
    ),
  );
  check('a manual mark is learning', () => manual.isDone('bavaBasraShas', 93));
  check(
    'a manual mark does not clear the plan',
    () => !manual.isDoneFor('zman', 'bavaBasraShas', 93),
  );
  final ledger2 = DayLedger.build(
    plan: plan,
    day: jan21,
    kinds: kinds(),
    log: manual,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    plans: PlanIndex([plan]),
  );
  eq(
    'the row says recorded, not counted',
    ledger2.items.first.rows.first.state,
    LedgerState.recordedNotCounted,
  );

  final planMark = logWithSix().append(
    Mark(
      id: 'pm',
      seq: 1001,
      seferId: 'bavaBasraShas',
      unit: 93,
      day: jan21,
      kind: MarkKind.done,
      planId: 'zman',
    ),
  );
  check(
    'a plan mark does clear the plan',
    () => planMark.isDoneFor('zman', 'bavaBasraShas', 93),
  );
  // "Done elsewhere" is the out-of-order case: the plan holds at 93, so it asks 93 and 94, and 94 was
  // already learned for this plan yesterday. The row must say so rather than ask for it again.
  final outOfOrder = logWithSix().append(
    Mark(
      id: 'oo',
      seq: 1002,
      seferId: 'bavaBasraShas',
      unit: 94,
      day: jan21,
      kind: MarkKind.done,
      planId: 'zman',
    ),
  );
  final ledger3 = DayLedger.build(
    plan: plan,
    day: jan21.addDays(1),
    kinds: kinds(),
    log: outOfOrder,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    plans: PlanIndex([plan]),
  );
  eq('the hole is asked', ledger3.items.first.rows.first.unit, 93);
  eq(
    'and the unit already learned says so',
    ledger3.items.first.rows[1].state,
    LedgerState.doneElsewhere,
  );

  // Reading a past day must not see a mark that had not happened yet.
  final readBack = DayLedger.build(
    plan: plan,
    day: jan21.addDays(-1),
    kinds: kinds(),
    log: planMark,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    plans: PlanIndex([plan]),
  );
  eq(
    'a mark from the future is not on yesterday',
    readBack.items.first.rows.first.state,
    LedgerState.notDone,
  );

  // **Three passes of one unit are three claims, not one** (`R6`, the app's `#50`). A wrapping range
  // asking for the same unit three times has three rows for it, and the second is satisfied by a
  // second tick *today* — a unit that is "done" once used to satisfy all three.
  final thricePlan = Plan(
    id: 'thrice',
    name: 'Thrice',
    items: [
      Item(
        id: 't1',
        // One unit asked for three times: the range is a single unit that wraps, so the day's three
        // passes are three rows for the same unit rather than three units (`R6`).
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 93,
          endUnit: 93,
          wraps: true,
        ),
      ),
    ],
    rows: [
      Row(
        id: 'tr0',
        itemId: 't1',
        when: const AnyDay(),
        op: RowOp.set,
        from: const Day(0),
        amount: const CountAmount(3),
      ),
    ],
  );
  DayLedger thrice(Log log) => DayLedger.build(
        plan: thricePlan,
        day: jan21,
        kinds: kinds(),
        log: log,
        sefers: SeferIndex([bavaBasra()]),
        plans: PlanIndex([thricePlan]),
      );
  final oneTick = logWithSix().append(
    Mark(
      id: 't1',
      seq: 2000,
      seferId: 'bavaBasraShas',
      unit: 93,
      day: jan21,
      kind: MarkKind.done,
      planId: 'thrice',
    ),
  );
  final thriceRows = thrice(oneTick).items.first.rows;
  eq('three rows for one unit', thriceRows.length, 3);
  eq('the first pass is done', thriceRows[0].state, LedgerState.doneHere);
  eq('the second is not', thriceRows[1].state, LedgerState.notDone);
  eq('the rows know how many passes', thriceRows[0].passesOnDay, 1);
  final twoTicks = oneTick.append(
    Mark(
      id: 't2',
      seq: 2001,
      seferId: 'bavaBasraShas',
      unit: 93,
      day: jan21,
      kind: MarkKind.done,
      planId: 'thrice',
    ),
  );
  eq(
    'a second tick satisfies the second pass',
    thrice(twoTicks).items.first.rows[1].state,
    LedgerState.doneHere,
  );
  eq(
    'and leaves the third owed',
    thrice(twoTicks).items.first.rows[2].state,
    LedgerState.notDone,
  );

  // **A review ticked today stays on the list** (`R9`): the due set is what was owed this morning.
  final selfReview = Plan(
    id: 'rev',
    name: 'Review',
    items: [
      Item(
        id: 'r1',
        scope: const NodeScope(seferId: 'bavaBasraShas', endUnit: 93),
      ),
      Item(id: 'r2', scope: const ReviewScope(ofPlanId: 'rev', windows: [7])),
    ],
    rows: [
      Row(
        id: 'rr0',
        itemId: 'r1',
        when: const AnyDay(),
        op: RowOp.set,
        from: const Day(0),
        amount: const CountAmount(1),
      ),
      Row(
        id: 'rr1',
        itemId: 'r2',
        when: const AnyDay(),
        op: RowOp.set,
        from: const Day(0),
      ),
    ],
  );
  final learnedLongAgo = Log([
    Mark(
      id: 'old',
      seq: 3000,
      seferId: 'bavaBasraShas',
      unit: 93,
      day: jan21.addDays(-30),
      kind: MarkKind.done,
      planId: 'rev',
    ),
  ]);
  DayLedger reviewLedger(Log log) => DayLedger.build(
        plan: selfReview,
        day: jan21,
        kinds: kinds(),
        log: log,
        sefers: SeferIndex([bavaBasra()]),
        plans: PlanIndex([selfReview]),
      );
  eq(
    'a unit a month old is due',
    reviewLedger(learnedLongAgo).items[1].rows.length,
    1,
  );
  final tickedNow = learnedLongAgo.append(
    Mark(
      id: 'today',
      seq: 3001,
      seferId: 'bavaBasraShas',
      unit: 93,
      day: jan21,
      kind: MarkKind.done,
      planId: 'rev',
    ),
  );
  eq(
    'and a review ticked today is still on the list',
    reviewLedger(tickedNow).items[1].rows.length,
    1,
  );
  eq(
    'and it reads as done',
    reviewLedger(tickedNow).items[1].rows.first.state,
    LedgerState.doneHere,
  );

  // Undo has to take back the mark it made, in the same fold.
  final undoneSameDay = Log([
    Mark(
      id: 'u1',
      seq: 1,
      seferId: 'bavaBasraShas',
      unit: 93,
      day: jan21,
      kind: MarkKind.done,
      planId: 'zman',
    ),
    Mark(
      id: 'u2',
      seq: 2,
      seferId: 'bavaBasraShas',
      unit: 93,
      day: jan21,
      kind: MarkKind.undone,
      planId: 'zman',
    ),
  ]);
  final ledger4 = DayLedger.build(
    plan: plan,
    day: jan21,
    kinds: kinds(),
    log: undoneSameDay,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    plans: PlanIndex([plan]),
  );
  eq(
    'done then undone is not done',
    ledger4.items.first.rows.first.state,
    LedgerState.notDone,
  );
  // Nothing was done for the plan, so the plan is still at its start — not at the six it never got.
  eq(
    'and the plan waits at its start',
    ledger4.items.first.rows.first.unit,
    87,
  );

  section('rate (unit-days)');
  final twice = logWithSix().append(
    Mark(
      id: 'dup',
      seq: 1003,
      seferId: 'bavaBasraShas',
      unit: 87,
      day: jan04,
      kind: MarkKind.done,
      planId: 'zman',
    ),
  );
  final standing = standingFor(
    plan: plan,
    log: twice,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    kinds: kinds(),
    asOf: jan21,
  );
  eq('six unit-days, not seven', standing.unitDays, 6);
  eq('total is the chain, reviews add none', standing.totalUnits, 106);
  eq('done units', standing.doneUnits, 6);
  check('a rate is reported', () => standing.ratePerDay != null);
  eq('and no recent window unless one is asked for', standing.recentDays, 0);
  check('a window not asked for is null, not zero', () => standing.recentPerDay == null);

  // **Both rates, or neither is the answer.** A whole-window average hides a plan that started well
  // and stopped; a seven-day window is noise on a plan three days old. The caller shows each with
  // the span it covers, so the package reports both and the span of each.
  final recent = standingFor(
    plan: plan,
    log: twice,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    kinds: kinds(),
    asOf: jan21,
    recentDays: 7,
  );
  check('the recent window reports a rate', () => recent.recentPerDay != null);
  check(
    'and its own span, never the window size',
    () => recent.recentDays > 0 && recent.recentDays <= 7,
  );
  check(
    'a seven-day window over a longer plan is not the whole-window rate by accident',
    () =>
        recent.recentPerDay != recent.ratePerDay ||
        recent.recentDays == recent.activeDays,
  );
  // **What counts as learned is supplied, not assumed.** The log can say which layers of a unit
  // are learned; whether that is enough is the app's rule (a configured set of mefarshim, or the
  // main layer by default), so it arrives as an argument — the same shape as the calendar `askFor`
  // is not allowed to know (`R15`).
  final rashiOnly = Log([
    Mark(
      id: 'l1',
      seq: 1,
      seferId: 'bavaBasraShas',
      unit: 87,
      day: jan04,
      kind: MarkKind.done,
      planId: 'zman',
      layers: const ['rashi'],
    ),
  ]);
  // **Counted up to the day before the one asked about.** A plan that finishes today must not
  // report itself finished today, and a unit ticked today is work not yet counted in a rate —
  // the same cutoff the catch-up shortfall deliberately does not make.
  final tickedToday = Log([
    Mark(
      id: 's1',
      seq: 1,
      seferId: 'bavaBasraShas',
      unit: 87,
      day: jan21,
      kind: MarkKind.done,
      planId: 'zman',
    ),
  ]);
  eq(
    'a tick on the day asked about is not counted yet',
    standingFor(
      plan: plan,
      log: tickedToday,
      sefers: SeferIndex([bavaBasra(), sukkah()]),
      kinds: kinds(),
      asOf: jan21,
    ).doneUnits,
    0,
  );
  eq(
    'and it counts the day after',
    standingFor(
      plan: plan,
      log: tickedToday,
      sefers: SeferIndex([bavaBasra(), sukkah()]),
      kinds: kinds(),
      asOf: jan21.addDays(1),
    ).doneUnits,
    1,
  );

  // **A correction withdraws the work, not only the day it named.** Five dapim ticked and one
  // un-ticked later is four dapim of work; a rate measured on five would sit beside a count of
  // four on the same screen.
  final corrected = Log([
    for (var unit = 87; unit <= 91; unit++)
      Mark(
        id: 'c$unit',
        seq: unit,
        seferId: 'bavaBasraShas',
        unit: unit,
        day: jan21.addDays(-18),
        kind: MarkKind.done,
        planId: 'zman',
      ),
    Mark(
      id: 'cu',
      seq: 200,
      seferId: 'bavaBasraShas',
      unit: 89,
      day: jan04,
      kind: MarkKind.undone,
      planId: 'zman',
    ),
  ]);
  final afterUndo = standingFor(
    plan: plan,
    log: corrected,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    kinds: kinds(),
    asOf: jan21,
  );
  eq('an un-tick later leaves four done', afterUndo.doneUnits, 4);
  eq('and four days of work, not five', afterUndo.unitDays, 4);

  final loose = standingFor(
    plan: plan,
    log: rashiOnly,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    kinds: kinds(),
    asOf: jan21,
  );
  eq('a mefaresh alone is learned as far as the log is concerned', loose.doneUnits, 1);
  final strict = standingFor(
    plan: plan,
    log: rashiOnly,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    kinds: kinds(),
    asOf: jan21,
    requires: (_) => const {'text'},
  );
  eq('but not a daf learned, when the text is what is required', strict.doneUnits, 0);

  section('where one step stands');
  // **A plan and its step answer different questions.** The plan moves ten a day across two
  // sefarim; whether *this* sefer lands by its date is a question about this sefer's scope, its own
  // marks and the days it asks for something on.
  final twoStep = Plan(
    id: 'ps',
    name: 'two steps',
    startsOn: jan21.addDays(-3),
    items: [
      Item(
        id: 's1',
        scope: const NodeScope(seferId: 'bavaBasraShas', startUnit: 1, endUnit: 10),
      ),
      Item(
        id: 's2',
        scope: const NodeScope(seferId: 'sukkah', startUnit: 1, endUnit: 10),
      ),
    ],
    rows: [
      Row(
        id: 'r1',
        itemId: 's1',
        when: const AnyDay(),
        op: RowOp.set,
        from: const Day(0),
        amount: const CountAmount(2),
      ),
      Row(
        id: 'r2',
        itemId: 's2',
        when: const AnyDay(),
        op: RowOp.set,
        from: const Day(0),
        amount: const CountAmount(3),
      ),
    ],
  );
  final stepLog = Log([
    for (var unit = 1; unit <= 3; unit++)
      Mark(
        id: 'st$unit',
        seq: unit,
        seferId: 'bavaBasraShas',
        unit: unit,
        day: jan21.addDays(-2),
        kind: MarkKind.done,
        planId: 'ps',
      ),
  ]);
  final step1 = itemStandingFor(
    plan: twoStep,
    itemId: 's1',
    log: stepLog,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    kinds: kinds(),
    asOf: jan21,
  );
  eq('the step counts its own scope, not the plan\'s', step1.doneUnits, 3);
  eq('and its own size', step1.totalUnits, 10);
  check(
    'its rate is over the days it asks for something on — three of them, one done a day',
    () => (step1.recentPerDay ?? 0) - 1 < 1e-9,
  );
  final step2 = itemStandingFor(
    plan: twoStep,
    itemId: 's2',
    log: stepLog,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    kinds: kinds(),
    asOf: jan21,
  );
  eq('the second step has none of it', step2.doneUnits, 0);
  check('and no rate before it has begun', () => step2.recentPerDay == null);

  section('what one step asks on a day');
  final day = jan21;
  eq(
    'the step answers for its own rows',
    askedForItem(
      plan: twoStep,
      item: twoStep.itemById('s1')!,
      day: day,
      kinds: kinds(),
      log: stepLog,
      sefers: SeferIndex([bavaBasra(), sukkah()]),
    ),
    2,
  );
  // **An item does not ask until the one before it is finished** — the package's own chain rule,
  // so the second step is waiting rather than asking its three.
  eq(
    'and a later step waits its turn',
    askedForItem(
      plan: twoStep,
      item: twoStep.itemById('s2')!,
      day: day,
      kinds: kinds(),
      log: stepLog,
      sefers: SeferIndex([bavaBasra(), sukkah()]),
    ),
    0,
  );

  section('a pace, and the day it lands on');
  // Two directions of one walk. A plan that rests on Shabbos cannot be paced by calendar days: the
  // day a rate lands on must count only days it asks for something, or the answer is quietly short.
  final paceStart = Day.parse('2026-01-01');
  int askOnWeekdays(Day d) => d.weekday == 7 ? 0 : 10; // rests on Shabbos
  final pace = paceFor(
    remaining: 100,
    from: paceStart,
    finish: paceStart.addDays(13),
    asksOn: askOnWeekdays,
  );
  eq('a hundred over twelve open days is nine a day', pace!.perDay, 9);
  eq('and the open days are counted, not the calendar ones', pace.openDays, 12);
  final landed = finishFrom(
    remaining: 100,
    from: paceStart,
    perDay: 9,
    asksOn: askOnWeekdays,
  );
  eq(
    'the same rate lands on twelve open days later',
    landed!.openDays,
    12,
  );
  eq('and skips the rest day on the way', landed.finish.weekday, 3);
  check(
    'nothing left to pace is null, not zero a day',
    () => paceFor(remaining: 0, from: paceStart, finish: paceStart.addDays(4), asksOn: (_) => 5) == null,
  );
  check(
    'a window with no open day has no answer',
    () => paceFor(remaining: 10, from: paceStart, finish: paceStart.addDays(2), asksOn: (_) => 0) == null,
  );

  section('what a plan is owed');
  // **The whole debt since the plan began, and the day you are looking at counts.** Three days at
  // two a day is six asked; two done is four owed. Not a rate, not a window: the number the reflow
  // sheet spreads and the plan screen prints.
  final owedPlan = Plan(
    id: 'ow',
    name: 'owed',
    startsOn: jan21.addDays(-2),
    items: [Item(id: 'o1', scope: NodeScope(seferId: 'bavaBasraShas'))],
    rows: [
      Row(
        id: 'or1',
        itemId: 'o1',
        when: const AnyDay(),
        op: RowOp.set,
        from: const Day(0),
        amount: const CountAmount(2),
      ),
    ],
  );
  final twoDone = Log([
    for (var unit = 1; unit <= 2; unit++)
      Mark(
        id: 'o$unit',
        seq: unit,
        seferId: 'bavaBasraShas',
        unit: unit,
        day: jan21.addDays(-2),
        kind: MarkKind.done,
        planId: 'ow',
      ),
  ]);
  int owedOn(Log log, Day asOf) => owedBy(
    plan: owedPlan,
    log: log,
    sefers: SeferIndex([bavaBasra()]),
    kinds: kinds(),
    asOf: asOf,
  );
  // Three days at two a day is six asked, and the start day itself counts — a plan begun on
  // Sunday has asked for Sunday's work by Sunday evening.
  eq('six asked, two done, four owed', owedOn(twoDone, jan21), 4);
  eq(
    'a day before the plan began is not asked for',
    owedOn(twoDone, jan21.addDays(-3)),
    0,
  );
  eq(
    'the debt grows while the work does not',
    owedOn(twoDone, jan21.addDays(1)),
    6,
  );
  eq(
    'and never goes below nothing owed',
    owedOn(
      Log([
        for (var unit = 1; unit <= 6; unit++)
          Mark(
            id: 'k$unit',
            seq: unit,
            seferId: 'bavaBasraShas',
            unit: unit,
            day: jan21.addDays(-2),
            kind: MarkKind.done,
            planId: 'ow',
          ),
      ]),
      jan21,
    ),
    0,
  );

  final young = standingFor(
    plan: plan,
    log: twice,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    kinds: kinds(),
    asOf: jan04,
    recentDays: 7,
  );
  eq('a window wider than the plan is the plan wide', young.recentDays, young.activeDays);

  section('preview (R12)');
  final pv = preview(
    plan: plan,
    from: jan21,
    log: logWithSix(),
    kinds: kinds(),
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    plans: PlanIndex([plan]),
  );
  check(
    'horizon reaches the plan target',
    () => pv.days.last.day >= Day.parse('2026-02-02'),
  );
  final d21 = pv.days.firstWhere((d) => d.day == jan21);
  eq('21 Jan asks 2', d21.total, 2);
  check('21 Jan is exact (rows only)', () => d21.exact);
  final d24 = pv.days.firstWhere((d) => d.day == jan24);
  eq('24 Jan asks the review set', d24.total, 6);
  check('24 Jan is projected (a review contributed)', () => !d24.exact);

  section('kinds (R15)');
  eqSet('a day can carry a kind', kinds().of(jan21), {'k1'});
  eqSet('a kind is a range', kinds().of(Day.parse('2026-02-01')), <String>{});
  eqSet(
    'collapse removes the assignments',
    kinds().withoutKind('k1').of(jan21),
    <String>{},
  );
  eq(
    'without the kind the base row wins',
    askUnits(askDay(plan, 'i1', jan21, dk: kinds().withoutKind('k1'))),
    4,
  );

  section('adjustments (R17)');
  throws(
    'an adjustment lasts one day',
    () => Row(
      id: 'adj',
      itemId: 'i1',
      when: const AnyDay(),
      op: RowOp.add,
      from: jan21,
      to: jan24,
      adjustment: true,
    ),
  );
  final adjust = Plan(
    id: 'p5',
    name: 'adjustment',
    items: [
      Item(
        id: 'a',
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 1,
          endUnit: 10,
        ),
      ),
    ],
    rows: [
      Row(
        id: 'a1',
        itemId: 'a',
        when: const AnyDay(),
        amount: const CountAmount(2),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
      ),
      Row(
        id: 'a2',
        itemId: 'a',
        when: OnDate(jan21),
        amount: const CountAmount(1),
        op: RowOp.add,
        from: jan21,
        to: jan21,
        adjustment: true,
      ),
    ],
  );
  eq('an adjustment adds on its day', askUnits(askDay(adjust, 'a', jan21)), 3);
  eq('and only its day', askUnits(askDay(adjust, 'a', jan21.addDays(1))), 2);

  section('spillover (R8, catch-up)');
  final catchPlan = Plan(
    id: 'catch',
    name: 'catch',
    spillover: Spillover.catchUp,
    items: [
      Item(
        id: 'c',
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 1,
          endUnit: 40,
        ),
      ),
    ],
    rows: [
      Row(
        id: 'c1',
        itemId: 'c',
        when: const AnyDay(),
        amount: const CountAmount(4),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
      ),
    ],
  );
  eq(
    'two missed days roll into today',
    askUnits(
      askDay(
        catchPlan,
        'c',
        Day.parse('2026-01-03'),
        log: Log.empty,
        dk: const DayKinds(),
      ),
    ),
    12,
  );
  eq(
    'ignore keeps today at its own ask',
    askUnits(askDay(withDate, 'a', jan21.addDays(-1))),
    2,
  );

  // `F11`: a tick the user took back is not work done, and the catch-up figure
  // is the one number that must never forgive it.
  final jan02 = Day.parse('2026-01-02');
  Log marks(List<(int, MarkKind)> made) => Log([
    for (var i = 0; i < made.length; i++)
      Mark(
        id: 'f$i',
        seq: i + 1,
        seferId: 'bavaBasraShas',
        unit: made[i].$1,
        day: jan02,
        kind: made[i].$2,
        planId: 'catch',
      ),
  ]);
  final stood = marks([for (var u = 1; u <= 4; u++) (u, MarkKind.done)]);
  eq(
    'four done on the day before pay the catch-up down',
    askUnits(
      askDay(
        catchPlan,
        'c',
        Day.parse('2026-01-03'),
        log: stood,
        dk: const DayKinds(),
      ),
    ),
    8,
  );
  final takenBack = marks([
    for (var u = 1; u <= 4; u++) (u, MarkKind.done),
    for (var u = 1; u <= 4; u++) (u, MarkKind.undone),
  ]);
  eq(
    'a tick taken back the same day does not pay it down',
    askUnits(
      askDay(
        catchPlan,
        'c',
        Day.parse('2026-01-03'),
        log: takenBack,
        dk: const DayKinds(),
      ),
    ),
    12,
  );
  final markedAgain = marks([
    for (var u = 1; u <= 4; u++) (u, MarkKind.done),
    (1, MarkKind.undone),
    (1, MarkKind.done),
  ]);
  eq(
    'and done, undone, done reads as done',
    askUnits(
      askDay(
        catchPlan,
        'c',
        Day.parse('2026-01-03'),
        log: markedAgain,
        dk: const DayKinds(),
      ),
    ),
    8,
  );
  final outside = marks([
    for (var u = 1; u <= 4; u++) (u, MarkKind.done),
    (41, MarkKind.done),
  ]);
  eq(
    'a unit outside the item does not pay for it',
    askUnits(
      askDay(
        catchPlan,
        'c',
        Day.parse('2026-01-03'),
        log: outside,
        dk: const DayKinds(),
      ),
    ),
    8,
  );

  section('health (R24)');
  final orphan = Plan(
    id: 'orphan',
    name: 'orphan',
    items: [
      Item(
        id: 'o',
        scope: const NodeScope(seferId: 'gone', startUnit: 1, endUnit: 5),
      ),
    ],
    rows: [
      Row(
        id: 'o1',
        itemId: 'o',
        when: const AnyDay(),
        amount: const CountAmount(1),
        op: RowOp.set,
        from: jan21,
      ),
    ],
  );
  eq(
    'a missing sefer covers nothing',
    healthOf(
      plan: orphan,
      from: jan21,
      log: Log.empty,
      kinds: const DayKinds(),
      sefers: SeferIndex([bavaBasra()]),
      plans: PlanIndex([orphan]),
    ),
    PlanHealth.coversNothing,
  );
  final silent = Plan(
    id: 'silent',
    name: 'silent',
    items: [
      Item(
        id: 's',
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 1,
          endUnit: 10,
        ),
      ),
    ],
    rows: [
      Row(
        id: 's1',
        itemId: 's',
        when: const AnyDay(),
        amount: const CountAmount(0),
        op: RowOp.set,
        from: jan21,
      ),
    ],
  );
  eq(
    'a plan asking 0 for a month asks nothing',
    healthOf(
      plan: silent,
      from: jan21,
      log: Log.empty,
      kinds: const DayKinds(),
      sefers: SeferIndex([bavaBasra()]),
      plans: PlanIndex([silent]),
    ),
    PlanHealth.asksNothing,
  );

  section('the target is a check (R8)');
  final st2 = standingFor(
    plan: plan,
    log: logWithSix(),
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    kinds: kinds(),
    asOf: jan21,
  );
  check(
    'a target yields the rate it would take',
    () => (st2.requiredPerDay ?? 0) > 0,
  );
  check('and a projection', () => st2.projectedFinish != null);
  check(
    'which is behind the target, as the data says',
    () => st2.onTrack == false,
  );

  section('templates (R23)');
  final copy = plan.duplicate(newId: 'zman2', shiftDays: 365);
  eq('a copy keeps its items', copy.items.length, plan.items.length);
  eq(
    'a copy shifts its dates',
    copy.rows.first.from,
    plan.rows.first.from.addDays(365),
  );
  eq(
    'a copy re-keys its rows to its own items',
    copy.rows.first.itemId,
    copy.items.first.id,
  );
  final copyReview =
      copy.items.where((i) => i.scope is ReviewScope).first.scope
          as ReviewScope;
  eq('a copy reviews itself, not the original', copyReview.ofPlanId, 'zman2');

  section('two plans, two books (R19)');
  final pA = Plan(
    id: 'a',
    name: 'A',
    items: [
      Item(
        id: 'ia',
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 1,
          endUnit: 5,
        ),
      ),
    ],
    rows: [
      Row(
        id: 'ra',
        itemId: 'ia',
        when: const AnyDay(),
        amount: const CountAmount(1),
        op: RowOp.set,
        from: jan21,
      ),
    ],
  );
  final pB = pA.duplicate(newId: 'b');
  eq('the copy is its own plan', pB.id, 'b');
  final oneMath = Log([
    Mark(
      id: 'm1',
      seq: 1,
      seferId: 'bavaBasraShas',
      unit: 1,
      day: jan21,
      kind: MarkKind.done,
      planId: 'a',
    ),
  ]);
  check(
    'a mark answers exactly one plan',
    () =>
        oneMath.isDoneFor('a', 'bavaBasraShas', 1) &&
        !oneMath.isDoneFor('b', 'bavaBasraShas', 1),
  );

  section('preview truncation (R12)');
  final short = preview(
    plan: plan,
    from: jan21,
    log: Log.empty,
    kinds: kinds(),
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    plans: PlanIndex([plan]),
    cap: 5,
  );
  check('a capped preview says it was cut', () => short.truncated);

  section('cycles (R7)');
  final dafPlan = Plan(
    id: 'dafYomi',
    name: 'Daf Yomi',
    items: [
      Item(
        id: 'dy',
        scope: const CycleScope(cycleId: 'dafYomi', seferId: 'berachosShas'),
      ),
    ],
    rows: [
      Row(
        id: 'd1',
        itemId: 'dy',
        when: const AnyDay(),
        amount: const CountAmount(2),
        op: RowOp.set,
        from: jan21,
      ),
    ],
  );
  final cycleLog = Log([
    Mark(
      id: 'cm',
      seq: 1,
      seferId: 'berachosShas',
      unit: 17,
      day: jan21,
      kind: MarkKind.done,
      planId: 'dafYomi',
    ),
  ]);
  final cyc = DayLedger.build(
    plan: dafPlan,
    day: jan21,
    kinds: const DayKinds(),
    log: cycleLog,
    sefers: SeferIndex([bavaBasra(), berachosShas()]),
    plans: PlanIndex([dafPlan]),
    cycleUnit: (id, d) => 17,
  );
  eq('a cycle asks a daf = two amudim', cyc.totalAsked, 2);
  eq(
    'and names the unit the calendar gave',
    cyc.items.first.rows.first.unit,
    17,
  );
  eq(
    'the mark clears it',
    cyc.items.first.rows.first.state,
    LedgerState.doneHere,
  );

  section('wrapping (R6)');
  final wrap = Plan(
    id: 'w',
    name: 'wrap',
    items: [
      Item(
        id: 'wi',
        scope: const NodeScope(
          seferId: 'sukkahShas',
          startUnit: 65,
          endUnit: 66,
          wraps: true,
        ),
      ),
    ],
    rows: [
      Row(
        id: 'w1',
        itemId: 'wi',
        when: const AnyDay(),
        amount: const CountAmount(3),
        op: RowOp.set,
        from: jan21,
      ),
    ],
  );
  final wl = DayLedger.build(
    plan: wrap,
    day: jan21,
    kinds: const DayKinds(),
    log: Log.empty,
    sefers: SeferIndex([sukkah()]),
    plans: PlanIndex([wrap]),
  );
  eqList(
    'a wrapping item asks the same units again',
    wl.items.first.rows.map((r) => r.unit).toList(),
    [65, 66, 65],
  );
  eqList(
    'and numbers the pass',
    wl.items.first.rows.map((r) => r.occurrence).toList(),
    [0, 0, 1],
  );

  section('a rule row is versioned (R16)');
  final revised = Plan(
    id: 'rev',
    name: 'revised',
    items: [
      Item(
        id: 'r',
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 1,
          endUnit: 40,
        ),
      ),
    ],
    rows: [
      Row(
        id: 'old',
        itemId: 'r',
        when: const AnyDay(),
        amount: const CountAmount(2),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
        to: Day.parse('2026-01-10'),
      ),
      Row(
        id: 'new',
        itemId: 'r',
        when: const AnyDay(),
        amount: const CountAmount(5),
        op: RowOp.set,
        from: Day.parse('2026-01-11'),
      ),
    ],
  );
  eq(
    'the old row governs its own days',
    askUnits(
      askDay(revised, 'r', Day.parse('2026-01-05'), dk: const DayKinds()),
    ),
    2,
  );
  eq(
    'the new row governs after it',
    askUnits(
      askDay(revised, 'r', Day.parse('2026-01-15'), dk: const DayKinds()),
    ),
    5,
  );

  section('a table of rows answers on its own (R3, R15, R17)');
  Row tableRow(When when, Amount? amount, {RowOp op = RowOp.set}) => Row(
        id: 't${when.runtimeType}${amount.hashCode}$op',
        itemId: 'i',
        when: when,
        op: op,
        from: const Day(0),
        amount: amount,
      );
  final table = [
    tableRow(const AnyDay(), const CountAmount(3)),
    tableRow(const OnWeekday(DateTime.friday), const CountAmount(1)),
    tableRow(const OnDayKind('yom-tov'), const CountAmount(9)),
    tableRow(
      OnRange(Day.parse('2026-01-20'), Day.parse('2026-01-22')),
      const CountAmount(0),
    ),
  ];
  final friday = Day.parse('2026-01-23'); // a Friday
  eq(
    'a weekday row beats the base',
    rowsAmount(table, friday, base: 3),
    1,
  );
  eq(
    'a day with no narrower row takes the base',
    rowsAmount(table, Day.parse('2026-01-19'), base: 3),
    3,
  );
  eq(
    // The order is `date > range > weekday > dayType > any` (`R15`), so a named weekday is the
    // narrower fact and the kind of day does not override it.
    'a weekday beats a kind of day',
    rowsAmount(table, friday, kinds: {'yom-tov'}, base: 3),
    1,
  );
  eq(
    'a run of days beats everything but a named date',
    rowsAmount(table, Day.parse('2026-01-21'), base: 3),
    0,
  );
  eq(
    'a row of 0 is a day off, and the base does not leak through it',
    rowsAmount(
      [tableRow(OnDate(Day.parse('2026-01-24')), const CountAmount(0))],
      Day.parse('2026-01-24'),
      base: 7,
    ),
    0,
  );
  eq(
    'no matching row is the base, which is a different answer from 0',
    rowsAmount(
      [tableRow(OnDate(Day.parse('2026-01-24')), const CountAmount(0))],
      Day.parse('2026-01-25'),
      base: 7,
    ),
    7,
  );
  eq(
    'an add row adjusts whatever else applies, whatever its specificity',
    rowsAmount(
      [
        tableRow(const OnWeekday(DateTime.friday), const CountAmount(2)),
        tableRow(
          OnRange(Day.parse('2026-01-20'), Day.parse('2026-01-31')),
          const CountAmount(1),
          op: RowOp.add,
        ),
      ],
      friday,
      base: 5,
    ),
    3,
  );
  eq(
    'two equally specific rows: the later one wins',
    rowsAmount(
      [
        tableRow(const OnWeekday(DateTime.friday), const CountAmount(2)),
        tableRow(const OnWeekday(DateTime.friday), const CountAmount(6)),
      ],
      friday,
      base: 0,
    ),
    6,
  );
  eq(
    'a boundary row is the base here, not a guess',
    rowsAmount(
      [tableRow(const AnyDay(), const BoundaryAmount('perek'))],
      friday,
      base: 4,
    ),
    4,
  );
  eq(
    'a total below zero is zero',
    rowsAmount(
      [
        tableRow(const OnWeekday(DateTime.friday), const CountAmount(2)),
        tableRow(const OnWeekday(DateTime.friday), const CountAmount(-5), op: RowOp.add),
      ],
      friday,
      base: 0,
    ),
    0,
  );

  section('a target never changes the ask (R8)');
  final withTarget = Plan(
    id: 'target',
    name: 'target',
    pacing: FinishBy(Day.parse('2026-03-01')),
    items: [
      Item(
        id: 't',
        scope: const NodeScope(
          seferId: 'bavaBasraShas',
          startUnit: 1,
          endUnit: 40,
        ),
        pacing: FinishBy(Day.parse('2026-02-01')),
      ),
    ],
    rows: [
      Row(
        id: 't1',
        itemId: 't',
        when: const AnyDay(),
        amount: const CountAmount(2),
        op: RowOp.set,
        from: Day.parse('2026-01-01'),
      ),
    ],
  );
  eq(
    'the ask is the row, not the target',
    askUnits(askDay(withTarget, 't', jan21, dk: const DayKinds())),
    2,
  );

  section('a cycle with no unit asks nothing (R7)');
  final cyclePreview = preview(
    plan: dafPlan,
    from: jan21,
    log: Log.empty,
    kinds: const DayKinds(),
    sefers: SeferIndex([berachosShas()]),
    plans: PlanIndex([dafPlan]),
  );
  eq('no calendar, no ask', cyclePreview.days.first.total, 0);

  section('catch-up is projected (R12)');
  final catchPv = preview(
    plan: catchPlan,
    from: Day.parse('2026-01-03'),
    log: Log.empty,
    kinds: const DayKinds(),
    sefers: SeferIndex([bavaBasra()]),
    plans: PlanIndex([catchPlan]),
  );
  check(
    'spillover makes the schedule a projection',
    () => !catchPv.days.first.exact,
  );

  section('a legacy document is refused (L8)');
  throws(
    'a document with cycles is not silently dropped',
    () => Document.fromJson({'version': 2, 'cycles': []}),
  );
  throws(
    'a document with goals is not silently dropped',
    () => Document.fromJson({'version': 2, 'goals': {}}),
  );

  section("the day's list is fixed (R9)");
  final ticked = logWithSix().append(
    Mark(
      id: 'tk',
      seq: 1003,
      seferId: 'bavaBasraShas',
      unit: 93,
      day: jan21,
      kind: MarkKind.done,
      planId: 'zman',
    ),
  );
  final sameDay = DayLedger.build(
    plan: plan,
    day: jan21,
    kinds: kinds(),
    log: ticked,
    sefers: SeferIndex([bavaBasra(), sukkah()]),
    plans: PlanIndex([plan]),
  );
  eq('the day still asks its two', sameDay.totalAsked, 2);
  eq(
    'and the first is ticked in place',
    sameDay.items.first.rows.first.state,
    LedgerState.doneHere,
  );
  eq(
    'with the second still waiting',
    sameDay.items.first.rows[1].state,
    LedgerState.notDone,
  );

  section('document (v2)');
  final doc = Document(
    kinds: kindTable(),
    dayKinds: kinds(),
    sefers: [bavaBasra(), sukkah(), berachosMishnayos()],
    plans: [plan, withDate],
    log: logWithSix(),
  );
  final round = DocumentCodec.decode(DocumentCodec.encode(doc));
  eq('round trip keeps the version', round.version, Document.currentVersion);
  eq('round trip keeps the plan', round.plans.first.name, 'Zman — Bava Basra');
  eq('round trip keeps a mark', round.log.marks.length, 6);
  eqSet('round trip keeps the kinds', round.dayKinds.of(jan21), {'k1'});
  check(
    'round trip is byte-stable',
    () => DocumentCodec.encode(round) == DocumentCodec.encode(doc),
  );
  throws(
    'a newer document is refused',
    () => Document.fromJson({'version': 99}),
  );

  // The vectors in `test/conformance/` are the artefact a port is judged by; replaying them here is
  // what stops them rotting into files nobody runs.
  section('conformance vectors');
  final vectors = replayConformance();
  _checks += vectors.checks;
  _failures += vectors.failures;
  if (vectors.checks == 0) {
    _failures++;
    stderr.writeln(
      '  FAIL no conformance vectors found under test/conformance/',
    );
  } else if (vectors.failures == 0) {
    stdout.writeln('  ok   ${vectors.checks} vectors replayed');
  }

  stdout.writeln('\n$_checks checks, $_failures failed');
  if (_failures != 0) exit(1);
}
