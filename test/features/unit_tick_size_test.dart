import 'package:chovos_hayom/core/day.dart';
import 'package:chovos_hayom/features/common/unit_tick.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The keypad is 240×324 (`AGENTS`-level constraint, not a preference). The
/// tick button carries no width of its own — it renders whatever label the
/// surface passes — so the one thing that can go wrong is a surface handing it a
/// label that does not fit. This measures it at the real size instead of
/// assuming.
void main() {
  final day = Day.of(DateTime(2026, 5, 1));

  Future<Size> pumpAt(
    WidgetTester tester, {
    required Size surface,
    required Widget child,
  }) async {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: Center(child: child)),
          ),
        ),
      ),
    );
    await tester.pump();
    return tester.getSize(find.byType(FilledButton));
  }

  Widget button(String? label) => UnitTick(
    nodeId: 'shas.moed.shabbos',
    unitIndex: 3,
    day: day,
    done: false,
    variant: TickVariant.button,
    label: label,
  );

  testWidgets('the tick button fits the keypad at its widest word', (
    tester,
  ) async {
    final size = await pumpAt(
      tester,
      surface: const Size(240, 324),
      child: button('סמן'),
    );
    expect(size.width, lessThanOrEqualTo(240));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long label wraps rather than overflowing the keypad', (
    tester,
  ) async {
    final size = await pumpAt(
      tester,
      surface: const Size(240, 324),
      child: button('סמן את הדף הזה כהושלם'),
    );
    expect(size.width, lessThanOrEqualTo(240));
    // A wrapped label grows the button's height; it must not be clipped or
    // spill. `takeException` catches the RenderFlex overflow that a Row-based
    // surface would produce instead.
    expect(tester.takeException(), isNull);
    expect(size.height, greaterThanOrEqualTo(36));
  });

  testWidgets('no label is still tappable, at the theme minimum', (
    tester,
  ) async {
    final size = await pumpAt(
      tester,
      surface: const Size(240, 324),
      child: button(null),
    );
    expect(size.width, lessThanOrEqualTo(240));
    expect(size.height, greaterThanOrEqualTo(36));
  });
}
