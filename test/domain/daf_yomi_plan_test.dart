import 'dart:io';

import 'package:chovos_hayom/core/daf_yomi.dart';
import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/data/catalog/json_catalog_repository.dart';
import 'package:chovos_hayom/domain/usecases/daf_yomi_plan.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:flutter_test/flutter_test.dart';

/// Daf Yomi as a plan, and the one thing that makes it true: **the mapping from
/// the cycle to the catalog is the identity**.
///
/// The cycle is 2,711 consecutive dapim; the catalog's Shas is 2,711 units in the
/// same order. So walking a whole cycle day by day must produce `1, 2, 3 … 2711`
/// with nothing repeated and nothing skipped — and that single assertion covers
/// the order of forty masechtos, every daf count, and the four masechtos that
/// share one printed pagination. It is the test `F19` was really asking for: the
/// data could look right masechta by masechta and still be off by one at a
/// boundary, and a boundary is where a wrong page number lives.
///
/// The **real** catalog is read from disk on purpose. A fake with three leaves
/// would prove the arithmetic and nothing about the cycle.
void main() {
  final catalog = JsonCatalogRepository.parse(
    File('assets/catalog/catalog.json').readAsStringSync(),
  );

  /// The first day of the 14th cycle, the one the published schedules describe.
  final cycleStart = DateTime.utc(2020, 1, 5);

  group('a whole cycle maps onto the catalog one daf at a time', () {
    test('2,711 consecutive days are units 1 to 2,711', () {
      final units = <int>[];
      for (var i = 0; i < 2711; i++) {
        final day = cycleStart.add(Duration(days: i));
        final position = dafYomiBavliOn(day);
        expect(position, isNotNull, reason: 'day $i of the cycle has no daf');
        final unit = DafYomiPlan.unitOf(
          catalog,
          DafPosition(masechta: position!.masechta, daf: position.daf),
        );
        expect(unit, isNotNull, reason: 'day $i is not a unit of the catalog');
        units.add(unit!);
      }
      expect(units, [for (var i = 1; i <= 2711; i++) i]);
    });

    test('the cycle start is Berachos 2, which is unit 1', () {
      final position = dafYomiBavliOn(cycleStart)!;
      expect(position.masechta, 1);
      expect(position.daf, 2);
      expect(DafYomiPlan.unitOf(catalog, DafPosition(masechta: 1, daf: 2)), 1);
    });

    test('the last day is Niddah 73, which is the last unit', () {
      final position = dafYomiBavliOn(cycleStart.add(const Duration(days: 2710)))!;
      expect(position.masechta, 40);
      expect(position.daf, 73);
      expect(
        DafYomiPlan.unitOf(catalog, DafPosition(masechta: 40, daf: 73)),
        2711,
      );
    });

    test('the day after the cycle ends is Berachos 2 again', () {
      final position = dafYomiBavliOn(cycleStart.add(const Duration(days: 2711)))!;
      expect(position.masechta, 1);
      expect(position.daf, 2);
    });
  });

  group('the plan that carries it', () {
    final plan = DafYomiPlan.planFrom(
      catalog: catalog,
      position: const DafPosition(masechta: 5, daf: 2),
      from: Day.of(cycleStart),
    )!;

    test('is one item over the whole Bavli, starting where the cycle is', () {
      expect(plan.items, hasLength(1));
      final item = plan.items.single;
      expect(item.nodeId, DafYomiPlan.rootId);
      // Shekalim 2 — the fifth masechta — is the first daf after Berachos,
      // Shabbos, Eruvin and Pesachim: 63 + 156 + 104 + 120 = 443 dapim behind it.
      expect(item.startUnit, 444);
      expect(item.endUnit, isNull, reason: 'the cycle runs to the end of Shas');
      expect(item.wrapsRange, isTrue, reason: 'and then starts again');
    });

    test('asks for one daf a day and owes nothing back', () {
      expect(plan.unitsPerDay, 1);
      expect(plan.pacing, const AmountPerDay(1));
      // `ignore` and not `slide`: the cycle moves for everybody on every day, so
      // a missed daf is not a debt — asking for two tomorrow would be inventing
      // a catch-up nobody's calendar has.
      expect(plan.spillover, SpilloverMode.ignore);
    });

    test('is identified by a fixed id, so asking twice updates one plan', () {
      final again = DafYomiPlan.planFrom(
        catalog: catalog,
        position: const DafPosition(masechta: 1, daf: 2),
        from: Day.of(cycleStart),
      )!;
      expect(again.id, plan.id);
      expect(again.id, DafYomiPlan.builtInId);
    });
  });

  group('a position the catalog cannot hold is refused, not clamped', () {
    test('a daf past the end of its masechta', () {
      // Berachos runs 2..64: daf 65 belongs to nobody, and answering 64 would
      // put the next masechta's first dapim on the wrong page.
      expect(
        DafYomiPlan.unitOf(catalog, const DafPosition(masechta: 1, daf: 65)),
        isNull,
      );
    });

    test('a masechta past the end of the cycle', () {
      expect(
        DafYomiPlan.unitOf(catalog, const DafPosition(masechta: 41, daf: 2)),
        isNull,
      );
    });

    test('and a plan cannot be built from one', () {
      expect(
        DafYomiPlan.planFrom(
          catalog: catalog,
          position: const DafPosition(masechta: 0, daf: 2),
          from: Day.of(cycleStart),
        ),
        isNull,
      );
    });
  });
}
