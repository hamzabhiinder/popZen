import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:popzen/main.dart';
import 'package:popzen/services/stats_service.dart';
import 'package:popzen/services/unlock_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _boot(WidgetTester tester) async {
  // Tall phone-like surface so every game card is on screen.
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await UnlockService.instance.init();
  await StatsService.instance.init();
  await tester.pumpWidget(const PopZenApp());
}

/// Screens with a running ticker never "settle", so pump manually.
Future<void> _open(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump(); // start the route transition
  await tester.pump(const Duration(seconds: 1)); // finish it
}

void main() {
  testWidgets('home lists the games', (tester) async {
    await _boot(tester);
    expect(find.text('PopZen'), findsOneWidget);
    expect(find.text('Pop-It'), findsOneWidget);
    expect(find.text('Slime'), findsOneWidget);
  });

  testWidgets('pop-it: swipe pops many bubbles, builds a combo, clears board',
      (tester) async {
    await _boot(tester);
    await _open(tester, 'Pop-It');
    expect(find.text('Rainbow'), findsOneWidget);

    final board = tester.getRect(find.byKey(const ValueKey('board')));
    // Sweep rows left->right, top->bottom to pop every bubble.
    for (var i = 0; i < 40; i++) {
      final y = board.top + board.height * (i + 0.5) / 40;
      final g = await tester.startGesture(Offset(board.left + 2, y));
      await g.moveTo(Offset(board.right - 2, y));
      await g.up();
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Board cleared => banner shows.
    expect(find.text('CLEARED!'), findsOneWidget);
    expect(StatsService.instance.boardsCleared, 1);

    // Let the refresh timer fire so no timers are pending.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('CLEARED!'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cut it: a swipe across the block slices it in two',
      (tester) async {
    await _boot(tester);
    await _open(tester, 'Cut It');
    // Let the block fall and settle onto the table.
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final r = tester.getRect(find.byKey(const ValueKey('cut-canvas')));
    final floor = r.top + r.height * 0.8;
    final blockMidY = floor - r.width * 0.15;
    final g = await tester.startGesture(Offset(r.center.dx, blockMidY - 200));
    await g.moveTo(Offset(r.center.dx, blockMidY + 190));
    await g.up();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('1 cuts'), findsOneWidget);
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('kinetic sand: digging and pouring stay stable', (tester) async {
    await _boot(tester);
    await _open(tester, 'Kinetic Sand');
    final r = tester.getRect(find.byKey(const ValueKey('sand-canvas')));
    final y = r.bottom - r.height * 0.2;

    final dig = await tester.startGesture(Offset(r.left + 40, y));
    await dig.moveTo(Offset(r.right - 40, y));
    await dig.up();
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    await tester.tap(find.text('Pour'));
    await tester.pump();
    final pour = await tester.startGesture(Offset(r.center.dx, r.top + 60));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await pour.up();
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('slime opens, reacts to touch and stays finite', (tester) async {
    await _boot(tester);
    await _open(tester, 'Slime');
    expect(find.text('0 squishes'), findsOneWidget);
    expect(find.text('Lime'), findsOneWidget);
    expect(find.text('Add-in: Glitter'), findsOneWidget);

    final gesture = await tester.startGesture(const Offset(200, 400));
    for (var i = 0; i < 30; i++) {
      await gesture.moveBy(const Offset(4, 4));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('1 squishes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
