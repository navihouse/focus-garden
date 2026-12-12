import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_garden/app_controller.dart';
import 'package:focus_garden/garden_theme.dart';
import 'package:focus_garden/main.dart';

void main() {
  final rail = find.byType(NavigationRail);
  final lens = find.byKey(const ValueKey('garden-rail-lens'));

  Future<void> showHome(WidgetTester tester,
      {Size size = const Size(1140, 820)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = AppController();
    addTearDown(c.dispose);
    await tester
        .pumpWidget(MaterialApp(theme: GardenTheme.dark, home: Home(c)));
    await tester.pumpAndSettle();
  }

  int? selected(WidgetTester tester) =>
      tester.widget<NavigationRail>(rail).selectedIndex;

  Rect tile(WidgetTester tester, String title) {
    final label = find.descendant(of: rail, matching: find.text(title));
    return tester.getRect(find
        .ancestor(of: label, matching: find.bySubtype<InkResponse>())
        .first);
  }

  Future<TestGesture> mouseOnDesktop(WidgetTester tester) async {
    await showHome(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    return mouse;
  }

  testWidgets(
      'hover glides through the gap between music and history without selecting',
      (tester) async {
    final mouse = await mouseOnDesktop(tester);
    expect(lens, findsNothing);
    final music = tile(tester, '音乐库');
    final history = tile(tester, '历史记录');
    final boundary = (music.bottom + history.top) / 2;
    for (final offset in [-19, -7, -1, 0, 1, 8, 20, 0]) {
      final y = boundary + offset;
      await mouse.moveTo(Offset(music.center.dx, y));
      await tester.pumpAndSettle();
      expect(tester.getRect(lens).center.dy, closeTo(y, .5));
      expect(selected(tester), 0);
    }
    await mouse.moveTo(tester.getRect(rail).centerRight + const Offset(20, 0));
    await tester.pumpAndSettle();
    expect(lens, findsNothing);
    await mouse.removePointer();
  });

  testWidgets('mouse click and drag commit only the destination under release',
      (tester) async {
    final mouse = await mouseOnDesktop(tester);
    final music = tile(tester, '音乐库').center;
    await mouse.down(music);
    await tester.pumpAndSettle();
    expect(selected(tester), 0);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(selected(tester), 3);
    final history = tile(tester, '历史记录').center;
    await mouse.down(tile(tester, '任务').center);
    await mouse.moveTo(history);
    await tester.pumpAndSettle();
    expect(selected(tester), 3);
    expect(tester.getRect(lens).center.dy, closeTo(history.dy, .5));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(selected(tester), 4);
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('blank space, leaving the rail and Escape cancel mouse selection',
      (tester) async {
    final mouse = await mouseOnDesktop(tester);
    final bounds = tester.getRect(rail);
    final music = tile(tester, '音乐库').center;
    for (final point in [
      bounds.bottomCenter - const Offset(0, 24),
      bounds.centerRight + const Offset(40, 0),
    ]) {
      await mouse.down(music);
      await tester.pumpAndSettle();
      expect(lens, findsOneWidget);
      await mouse.moveTo(point);
      await tester.pumpAndSettle();
      expect(lens, findsNothing);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(selected(tester), 0);
    }
    // A stationary press would otherwise still qualify as a native tap.
    for (final target in [music, tile(tester, '历史记录').center]) {
      await mouse.down(music);
      await mouse.moveTo(target);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(lens, findsNothing);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(selected(tester), 0);
    }
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('a scrolled rail uses the visible destinations for mouse release',
      (tester) async {
    await showHome(tester, size: const Size(1140, 436));
    final scroll = Scrollable.of(tester
            .element(find.descendant(of: rail, matching: find.text('任务'))))
        .position;
    expect(scroll.maxScrollExtent, greaterThan(0));
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    final point = tile(tester, '历史记录').center;
    await mouse.moveTo(point);
    await tester.pumpAndSettle();
    expect(tester.getCenter(lens).dy, closeTo(point.dy, .5));
    await mouse.down(point);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(selected(tester), 4);
    await mouse.removePointer();
  });

  testWidgets('narrow screens retain touch navigation without a rail lens',
      (tester) async {
    await showHome(tester, size: const Size(390, 844));
    final bar = find.byType(NavigationBar);
    expect(rail, findsNothing);
    await tester.tap(find.descendant(of: bar, matching: find.text('音乐库')));
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(bar).selectedIndex, 3);
    expect(lens, findsNothing);
  });
}
