import 'package:chovos_model/chovos_model.dart' as model;
import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/domain/entities/catalog.dart';
import 'package:chovos_hayom/domain/entities/catalog_node.dart';
import 'package:chovos_hayom/domain/entities/enums.dart';
import 'package:chovos_hayom/domain/entities/learning_event.dart';
import 'package:chovos_hayom/domain/usecases/recurrence.dart';
import 'package:chovos_hayom/domain/usecases/fold_log.dart';
import 'package:chovos_hayom/domain/usecases/learning_plan.dart';
import 'package:chovos_hayom/domain/usecases/plan_targets.dart';
import 'package:chovos_hayom/domain/usecases/plan_to_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tmp', () {
    final catalog = Catalog(const [
      CatalogNode(id: 'root', parentId: null, name: 'R', kind: NodeKind.category),
      CatalogNode(
        id: 'shas.moed.shabbos',
        parentId: 'root',
        name: 'Shabbos',
        kind: NodeKind.leaf,
        unitCount: 157,
        unitOffset: 2,
      ),
    ]);
    final plan = LearningPlan(
      id: 'p',
      name: 'Shabbos',
      unitsPerDay: 2,
      startDay: Day.of(DateTime(2026, 1, 5)),
      assignments: const [PlanAssignment(id: 'a', rule: DailyRule())],
      items: [
        PlanItem(
          id: 'p-1',
          nodeId: 'shas.moed.shabbos',
          finishBy: Day.of(DateTime(2026, 4, 11)),
        ),
      ],
    );
    final events = <LearningEvent>[];
    final chain = PlanTargets.chain(
      plan,
      catalog,
      FoldLog.fold(events),
      Day.of(DateTime(2026, 1, 10)),
      log: LogToModel.of(events, catalog),
    );
    // ignore: avoid_print
    print('chain: remaining=${chain?.remaining} needs=${chain?.needsPerDay} rate=${chain?.recentPerDay} finish=${chain?.finish}');
    final step = PlanTargets.current(
      plan,
      catalog,
      FoldLog.fold(events),
      Day.of(DateTime(2026, 1, 10)),
      log: LogToModel.of(events, catalog),
    );
    // ignore: avoid_print
    print('step: remaining=${step?.remaining} needs=${step?.needsPerDay} rate=${step?.recentPerDay}');
  });
}
