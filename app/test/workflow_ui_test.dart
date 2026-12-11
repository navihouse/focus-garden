import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_garden/app_controller.dart';
import 'package:focus_garden/data/store.dart';
import 'package:focus_garden/domain/models.dart';
import 'package:focus_garden/main.dart';
import 'package:focus_garden/task_editor.dart';

void main() {
  Future<void> desktop(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1180, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Finder field(String key) => find.byKey(ValueKey(key));
  FocusNode focus(WidgetTester tester, Finder parent) => tester
      .widget<TextField>(
          find.descendant(of: parent, matching: find.byType(TextField)))
      .focusNode!;

  testWidgets(
      'Enter continues entry, existing Enter advances, dots drag and only delete',
      (tester) async {
    await desktop(tester);
    TaskItem? saved;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (ctx) => TextButton(
                    onPressed: () async {
                      saved = await showDialog<TaskItem>(
                          context: ctx, builder: (_) => const TaskEditor());
                    },
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(field('task-name'), 'Math');
    for (final name in ['First', 'Second', 'Third']) {
      await tester.enterText(field('new-subtask'), name);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(focus(tester, field('new-subtask')).hasFocus, true);
      expect(
          tester.widget<TextFormField>(field('new-subtask')).controller!.text,
          '');
    }
    final names = tester
        .widgetList<TextFormField>(find.byType(TextFormField))
        .where((w) => w.key.toString().contains('step-name-'))
        .toList();
    await tester.showKeyboard(find.byKey(names.first.key!));
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(focus(tester, find.byKey(names[1].key!)).hasFocus, true);
    final handles = find.byType(ReorderableDragStartListener);
    final firstHandle = tester.getCenter(handles.first);
    final lastHandle = tester.getCenter(handles.last);
    final gesture =
        await tester.startGesture(firstHandle, kind: PointerDeviceKind.mouse);
    await gesture.moveBy(const Offset(0, 12));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveTo(lastHandle + const Offset(0, 80));
    await tester.pump(const Duration(milliseconds: 500));
    await gesture.up();
    await tester.pumpAndSettle();
    final list = tester.widget<ReorderableListView>(field('subtask-list'));
    expect(list.itemCount, 3);
    // A click still opens the menu; it must not start a drag or contain move actions.
    await tester.tap(find.byTooltip('拖动排序，点击删除').first);
    await tester.pumpAndSettle();
    expect(find.text('上移'), findsNothing);
    expect(find.text('下移'), findsNothing);
    expect(find.text('删除子任务'), findsOneWidget);
    await tester.tap(find.text('删除子任务'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved!.subtasks.map((s) => s.name), ['Third', 'First']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('off-screen empty subtask blocks save without an exception',
      (tester) async {
    await desktop(tester);
    final task = TaskItem(
        id: 'many',
        name: 'Many steps',
        modified: DateTime.utc(2026),
        subtasks:
            List.generate(12, (i) => SubtaskItem(id: 's$i', name: 'Step $i')));
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: TaskEditor(task: task))));
    await tester.enterText(field('step-name-s0'), '');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.drag(field('subtask-list'), const Offset(0, -650));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请填写所有子任务名称'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'resizing the pinned panel scales the dial, text and controls together',
      (tester) async {
    await desktop(tester);
    final c = AppController()..focusPinned = true;
    addTearDown(c.dispose);
    final parts = [
      find.byType(CircularProgressIndicator),
      find.text('25:00'),
      find.text('开始专注'),
    ];
    Size paintedSize(Finder finder) {
      final box = tester.renderObject<RenderBox>(finder);
      return MatrixUtils.transformRect(
              box.getTransformTo(null), box.paintBounds)
          .size;
    }

    tester.view.physicalSize = const Size(402, 358);
    await tester.pumpWidget(MaterialApp(home: Home(c)));
    await tester.pumpAndSettle();
    final original = parts.map(paintedSize).toList();
    for (final scale in [0.65, 1.6]) {
      tester.view.physicalSize = Size(402 * scale, 358 * scale);
      await tester.pumpAndSettle();
      for (var i = 0; i < parts.length; i++) {
        final actual = paintedSize(parts[i]);
        expect(actual.width / original[i].width, closeTo(scale, .01));
        expect(actual.height / original[i].height, closeTo(scale, .01));
      }
      expect(find.text('开始专注').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('glass foreground stays neutral on a $brightness theme',
        (tester) async {
      await desktop(tester);
      tester.view.physicalSize = const Size(402, 358);
      final c = AppController()..focusPinned = true;
      addTearDown(c.dispose);
      Future<void> render() async {
        await tester.pumpWidget(MaterialApp(
            theme: ThemeData(
                brightness: brightness, colorSchemeSeed: Colors.green),
            home: Home(c)));
        await tester.pumpAndSettle();
      }

      await render();
      final surface = tester.widget<Material>(field('pinned-glass-surface'));
      expect(surface.type, MaterialType.transparency);
      final decoration =
          (surface.child! as DecoratedBox).decoration as BoxDecoration;
      expect(decoration.gradient, isNull);
      expect(decoration.borderRadius, BorderRadius.circular(8));
      expect(decoration.color, isNull);
      final dial = find.byType(CircularProgressIndicator);
      expect(
          tester.widget<CircularProgressIndicator>(dial).color, Colors.white);
      expect(
          tester.widget<Text>(find.text('25:00')).style?.color, Colors.white);
      expect(Theme.of(tester.element(find.text('开始专注'))).colorScheme.primary,
          Colors.white);

      c.engine.startRest(60, c.clock.elapsedMilliseconds);
      await render();
      expect(find.text('休息'), findsOneWidget);
      expect(
          tester.widget<CircularProgressIndicator>(dial).color, Colors.white);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'unavailable native glass uses an opaque neutral surface with active controls',
      (tester) async {
    await desktop(tester);
    tester.view.physicalSize = const Size(402, 358);
    final c = AppController()
      ..focusPinned = true
      ..pinnedGlassAvailable = false;
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(home: Home(c)));
    await tester.pumpAndSettle();
    final surface = tester.widget<Material>(field('pinned-glass-surface'));
    final decoration =
        (surface.child! as DecoratedBox).decoration as BoxDecoration;
    expect(decoration.color, const Color(0xff272727));
    expect(tester.widget<Text>(find.text('25:00')).style?.color, Colors.white);
    expect(find.text('开始专注').hitTestable(), findsOneWidget);
    expect(
        find.byWidgetPredicate((w) => w is FilledButton && w.onPressed != null),
        findsOneWidget);
  });

  testWidgets(
      'compact timer controls, dragging and opacity menu work in the pinned window',
      (tester) async {
    await desktop(tester);
    tester.view.physicalSize = const Size(402, 358);
    final c = AppController()
      ..store = LocalStore.testing(NativeDatabase.memory())
      ..focusPinned = true;
    addTearDown(c.store.close);
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(AppController.native, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(AppController.native, null));
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home:
            ListenableBuilder(listenable: c, builder: (_, child) => Home(c))));
    await tester.tap(find.text('开始专注'));
    await tester.pumpAndSettle();
    expect(find.text('正在计时'), findsOneWidget);
    await tester.tap(find.text('暂停计时'));
    await tester.pumpAndSettle();
    expect(find.text('已暂停'), findsOneWidget);
    await tester.tap(find.text('继续计时'));
    await tester.pumpAndSettle();
    expect(find.text('暂停计时'), findsOneWidget);
    expect(calls.where((e) => e.method == 'startPinnedWindowDrag'), isEmpty);

    final dial = tester.getCenter(find.byType(CircularProgressIndicator));
    await tester.dragFrom(dial, const Offset(30, 35),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(
        calls.where((e) => e.method == 'startPinnedWindowDrag'), hasLength(1));
    await tester.tapAt(dial,
        buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('透明度 60%'));
    await tester.pumpAndSettle();
    expect(c.settings.pinnedTransparency, .60);
    expect(calls.last.method, 'setPinnedWindowOpacity');
    expect(c.active, isTrue);
    await tester.tap(find.text('提前结束'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始短休息'));
    await tester.pumpAndSettle();
    expect(find.text('休息'), findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.moveTo(const Offset(380, 24));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('置顶窗口选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消置顶'));
    await tester.pumpAndSettle();
    expect(c.focusPinned, isFalse);
    expect(c.isRest, isTrue);
    expect(tester.takeException(), isNull);
    await mouse.removePointer();
  });

  testWidgets(
      'opening details alone does not complete, circle works, delete is confirmed and pin hides navigation',
      (tester) async {
    await desktop(tester);
    final c = AppController()
      ..store = LocalStore.testing(NativeDatabase.memory());
    addTearDown(c.store.close);
    for (final id in ['a', 'b']) {
      await c.store.task(
          TaskItem(id: id, name: 'Task $id', modified: DateTime.utc(2026)));
    }
    await c.refresh();
    var rings = 0;
    final pinCalls = <bool>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(AppController.native, (call) async {
      if (call.method == 'taskCompleted') rings++;
      if (call.method == 'setPinnedWindow') {
        pinCalls.add((call.arguments as Map)['pinned'] as bool);
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(AppController.native, null);
    });
    await tester.pumpWidget(MaterialApp(
        home:
            ListenableBuilder(listenable: c, builder: (_, child) => Home(c))));
    await tester.tap(field('focus-pin'));
    await tester.pumpAndSettle();
    expect(pinCalls, [true]);
    tester.view.physicalSize = const Size(402, 358);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(Card), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byTooltip('设置'), findsNothing);
    expect(find.text('专注任务'), findsNothing);
    expect(find.text('开始专注'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(pinCalls, [true, false]);
    tester.view.physicalSize = const Size(1180, 1000);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.tap(find.text('任务').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Task a'));
    await tester.pumpAndSettle();
    expect(c.tasks.first.status, 'todo');
    expect(find.text('已完成'), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(rings, 0);
    await tester.tap(field('complete-task-a'));
    await tester.pumpAndSettle();
    expect(c.tasks.last.id, 'a');
    expect(c.tasks.last.status, 'done');
    expect(rings, 1);
    expect(find.byKey(const ValueKey('task-card-a')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('completed-tasks')));
    await tester.pumpAndSettle();
    await tester.tap(field('task-menu-a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除任务'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(c.tasks.length, 2);
    await tester.tap(field('task-menu-a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除任务'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(c.tasks.map((t) => t.id), ['b']);
    expect((await c.store.tasks()).single.id, 'b');
    expect(rings, 1);
    expect(tester.takeException(), isNull);
  });
}
