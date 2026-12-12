import 'dart:io';
import 'dart:ui' as ui;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_garden/app_background.dart';
import 'package:focus_garden/app_controller.dart';
import 'package:focus_garden/data/store.dart';
import 'package:focus_garden/domain/hotkey.dart';
import 'package:focus_garden/domain/models.dart';
import 'package:focus_garden/garden_theme.dart';
import 'package:focus_garden/glass_settings.dart';
import 'package:focus_garden/hotkey_editor.dart';
import 'package:focus_garden/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'history labels invalid sessions and task totals use only valid focus',
      (tester) async {
    tester.view.physicalSize = const Size(1180, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = AppController();
    addTearDown(c.dispose);
    final a = DateTime.utc(2026, 10, 19);
    c.tasks = [TaskItem(id: 'task', name: 'Physics', estimate: 3, modified: a)];
    c.sessions = [
      for (final seconds in [59, 60])
        FocusSession(
            id: '$seconds',
            device: 'test',
            taskId: 'task',
            taskName: 'Physics',
            plannedSeconds: seconds,
            started: a,
            ended: a.add(Duration(seconds: seconds)),
            spans: [TimeSpan(a, a.add(Duration(seconds: seconds)))],
            completed: true,
            reason: 'completed')
    ];
    await tester.pumpWidget(MaterialApp(home: Home(c)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('任务').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('完成 1 / 3 个番茄 · 1.0 分钟'), findsOneWidget);
    await tester.tap(find.text('历史记录').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('无效自习（不足 1 分钟）'), findsOneWidget);
    expect(find.textContaining('有效专注 1.0 分钟'), findsOneWidget);
    await tester.tap(find.text('无效自习'));
    await tester.pumpAndSettle();
    expect(find.text('Physics'), findsOneWidget);
    expect(find.textContaining('有效专注 0.0 分钟'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final brightness in Brightness.values) {
    testWidgets(
        'background controls preview, cancel and save on narrow $brightness screen',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = AppController()
        ..store = LocalStore.testing(NativeDatabase.memory())
        ..settings = const Settings(
            backgroundPath: 'missing.png', cardTransparency: .65);
      addTearDown(c.store.close);
      addTearDown(c.dispose);
      await tester.pumpWidget(
          MaterialApp(theme: ThemeData(brightness: brightness), home: Home(c)));
      Future<void> change() async {
        await tester.tap(find.byTooltip('设置'));
        await tester.pumpAndSettle();
        final slider = find.byKey(const ValueKey('card-transparency'));
        await tester.ensureVisible(slider);
        await tester.pumpAndSettle();
        tester.widget<Slider>(slider).onChanged!(1);
        await tester.pumpAndSettle();
        expect(find.text('卡片透明度 100%'), findsOneWidget);
        final preview = find.byKey(const ValueKey('background-card-preview'));
        expect(Theme.of(tester.element(preview)).cardTheme.color!.a, 0);
      }

      await change();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(c.settings.cardTransparency, .65);
      await change();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(c.settings.cardTransparency, 1);
      expect(
          Settings.fromJson(asJson(await c.store.get('settings')))
              .cardTransparency,
          1);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('glass preview has room for enlarged system text',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: Scaffold(
            body: SingleChildScrollView(
                child: GlassSettings(
          theme: 'dark',
          background: null,
          imageOpacity: 1,
          transparency: .52,
          blur: 15,
          onChanged: (_, __) {},
        ))),
      ),
    ));
    expect(find.text('玻璃效果预览'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('older and malformed glass settings stay within slider limits', () {
    final legacy = const Settings(cardTransparency: .71).toJson()
      ..remove('glassBlur');
    expect(Settings.fromJson(legacy).glassBlur, 15);
    expect(Settings.fromJson(legacy).cardTransparency, .71);
    for (final (input, expected) in [
      (-2, 0.0),
      (0, 0.0),
      (25, 25.0),
      (80, 30.0),
      (double.nan, 15.0),
      ('invalid', 15.0),
      (null, 15.0)
    ]) {
      expect(Settings.fromJson({...legacy, 'glassBlur': input}).glassBlur,
          expected);
    }
    expect(
        Settings.fromJson({...legacy, 'cardTransparency': -1}).cardTransparency,
        0);
    expect(
        Settings.fromJson({...legacy, 'cardTransparency': 4}).cardTransparency,
        1);
  });

  testWidgets(
      'default landscape previews glass, resets, cancels and persists both controls',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = AppController()
      ..store = LocalStore.testing(NativeDatabase.memory())
      ..settings = const Settings(
          glassBlur: 9, cardTransparency: .67, pinnedTransparency: .31);
    addTearDown(c.store.close);
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
        theme: GardenTheme.dark,
        home:
            ListenableBuilder(listenable: c, builder: (_, child) => Home(c))));
    final blur = find.byKey(const ValueKey('glass-blur'));
    final transparency = find.byKey(const ValueKey('card-transparency'));
    final reset = find.byKey(const ValueKey('reset-glass'));
    BackdropFilter filter(String key) => tester.widget<BackdropFilter>(find
        .descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(BackdropFilter))
        .first);
    double previewAlpha() {
      final decoration =
          (filter('background-card-preview').child as DecoratedBox).decoration
              as BoxDecoration;
      return decoration.gradient!.colors[1].a;
    }

    Future<void> change(Finder slider, double value) async {
      await tester.ensureVisible(slider);
      tester.widget<Slider>(slider).onChanged!(value);
      await tester.pumpAndSettle();
    }

    Future<void> open() async {
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(blur);
      await tester.pumpAndSettle();
    }

    await open();
    expect(tester.widget<Slider>(blur).value, 9);
    expect(tester.widget<Slider>(transparency).value, .67);
    await change(blur, 0);
    expect(find.text('磨砂强度 关闭'), findsOneWidget);
    expect(filter('background-card-preview').enabled, isFalse);
    await change(blur, 30);
    expect(filter('background-card-preview').enabled, isTrue);
    final initialAlpha = previewAlpha();
    await change(transparency, 1);
    expect(previewAlpha(), lessThan(initialAlpha));
    await change(transparency, 0);
    expect(previewAlpha(), 1);
    expect(filter('background-card-preview').enabled, isFalse);
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(blur).value, 15);
    expect(tester.widget<Slider>(transparency).value, .52);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(c.settings.glassBlur, 9);
    expect(c.settings.cardTransparency, .67);
    await open();
    await change(blur, 23);
    await change(transparency, .74);
    final expected =
        ui.ImageFilter.blur(sigmaX: 23, sigmaY: 23, tileMode: TileMode.clamp);
    expect(filter('background-card-preview').filter, expected);
    expect(c.settings.glassBlur, 9);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final saved = Settings.fromJson(asJson(await c.store.get('settings')));
    expect(saved.glassBlur, 23);
    expect(saved.cardTransparency, .74);
    expect(saved.pinnedTransparency, .31);
    expect(filter('focus-glass').filter, expected);
    expect(tester.takeException(), isNull);
  });

  test('legacy settings default; custom keys and transparency round trip', () {
    final old = const Settings().toJson()
      ..remove('musicHotkey')
      ..remove('timerHotkey')
      ..remove('cardTransparency');
    final restored = Settings.fromJson(old);
    expect(restored.musicHotkey.label, 'Ctrl + Shift + 空格');
    expect(restored.timerHotkey.label, 'Ctrl + Alt + 空格');
    expect(restored.cardTransparency, .65);
    final custom = Settings.fromJson(const Settings(
            cardTransparency: .9,
            musicHotkey: HotkeyBinding(6, 0x4d),
            timerHotkey: HotkeyBinding(3, 0x70))
        .toJson());
    expect(custom.musicHotkey.label, 'Ctrl + Shift + M');
    expect(custom.timerHotkey.label, 'Ctrl + Alt + F1');
    expect(custom.cardTransparency, .9);
    expect(
        HotkeyBinding.fromJson(
                {'modifiers': 8, 'keyCode': 65}, HotkeyBinding.musicDefault)
            .label,
        restored.musicHotkey.label);
  });
  testWidgets('pin transparency can be saved without selecting wallpaper',
      (tester) async {
    final c = AppController()
      ..store = LocalStore.testing(NativeDatabase.memory());
    addTearDown(c.store.close);
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(home: Home(c)));
    Future<void> adjust() async {
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      final slider = find.byKey(const ValueKey('pinned-transparency'));
      await tester.ensureVisible(slider);
      tester.widget<Slider>(slider).onChanged!(.37);
      await tester.pumpAndSettle();
      expect(find.text('置顶窗口透明度 37%'), findsOneWidget);
    }

    await adjust();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(c.settings.pinnedTransparency, Settings.defaultPinnedTransparency);
    await adjust();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(asJson(await c.store.get('settings'))['pinnedTransparency'], .37);
    expect(c.settings.backgroundPath, isNull);
    expect(c.settings.cardTransparency, const Settings().cardTransparency);
  }, skip: !Platform.isWindows);
  test('pinned transparency migrates independently of wallpaper settings', () {
    final legacy = const Settings(cardTransparency: .95).toJson()
      ..remove('pinnedTransparency');
    expect(Settings.fromJson(legacy).pinnedTransparency, .2);
    for (final (input, expected) in [
      (-1, 0.0),
      (.33, .33),
      (1, .7),
      ('invalid', .2),
      (null, .2)
    ]) {
      final parsed =
          Settings.fromJson({...legacy, 'pinnedTransparency': input});
      expect(parsed.pinnedTransparency, expected);
      expect(parsed.cardTransparency, .95);
    }
  });
  test(
      'pin uses saved opacity, a failed update preserves it, and re-entry restores it',
      () async {
    final c = AppController()
      ..store = LocalStore.testing(NativeDatabase.memory());
    addTearDown(c.store.close);
    addTearDown(c.dispose);
    final calls = <MethodCall>[];
    var fail = false;
    var hasGlass = false;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(AppController.native, (call) async {
      calls.add(call);
      if (fail) throw PlatformException(code: 'window');
      return hasGlass;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(AppController.native, null));
    await c.setPinnedTransparency(.45);
    expect(calls, isEmpty);
    fail = true;
    await expectLater(
        c.setFocusPinned(true), throwsA(isA<PlatformException>()));
    expect(c.focusPinned, isFalse);
    fail = false;
    await c.setFocusPinned(true);
    expect(calls.last.arguments, {'pinned': true, 'opacity': .55});
    expect(c.focusPinned, isTrue);
    expect(c.pinnedGlassAvailable, isFalse);
    fail = true;
    await expectLater(
        c.setPinnedTransparency(.3), throwsA(isA<PlatformException>()));
    expect(c.settings.pinnedTransparency, .45);
    expect(asJson(await c.store.get('settings'))['pinnedTransparency'], .45);
    fail = false;
    hasGlass = true;
    await c.setPinnedTransparency(.65);
    expect(c.pinnedGlassAvailable, isTrue);
    expect(calls.last.method, 'setPinnedWindowOpacity');
    expect(calls.last.arguments['opacity'], closeTo(.35, 1e-9));
    await c.setFocusPinned(false);
    expect(c.focusPinned, isFalse);
    await c.setFocusPinned(true);
    expect(calls.last.arguments['opacity'], closeTo(.35, 1e-9));
    expect(
        Settings.fromJson(asJson(await c.store.get('settings')))
            .pinnedTransparency,
        .65);
  }, skip: !Platform.isWindows);
  test(
      'recorder restricts reserved/unmodified keys and accepts modifiers and F11',
      () {
    expect(
        bindingForKey(LogicalKeyboardKey.keyM,
                control: true, alt: false, shift: true)!
            .label,
        'Ctrl + Shift + M');
    expect(
        bindingForKey(LogicalKeyboardKey.keyM,
            control: false, alt: false, shift: true),
        isNull);
    expect(
        bindingForKey(LogicalKeyboardKey.f12,
            control: true, alt: false, shift: false),
        isNull);
    expect(
        bindingForKey(LogicalKeyboardKey.f11,
                control: false, alt: true, shift: false)!
            .label,
        'Alt + F11');
  });
  test(
      'registration conflict leaves settings and persisted values unchanged; success survives reload',
      () async {
    final c = AppController()
      ..store = LocalStore.testing(NativeDatabase.memory());
    addTearDown(c.store.close);
    addTearDown(c.dispose);
    var conflict = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppController.native, (call) async {
      if (call.method == 'registerHotkeys') {
        return conflict
            ? {
                'accepted': false,
                'music': false,
                'timer': true,
                'restored': {'music': true, 'timer': true}
              }
            : {'accepted': true, 'music': true, 'timer': true};
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppController.native, null));
    const custom =
        Settings(cardTransparency: .85, musicHotkey: HotkeyBinding(6, 0x4d));
    await expectLater(c.saveSettings(custom), throwsFormatException);
    expect(c.settings.musicHotkey.label, HotkeyBinding.musicDefault.label);
    expect(await c.store.get('settings'), isNull);
    await expectLater(
        c.saveSettings(const Settings(timerHotkey: HotkeyBinding.musicDefault)),
        throwsFormatException);
    conflict = false;
    await c.saveSettings(custom);
    final saved = Settings.fromJson(asJson(await c.store.get('settings')));
    expect(saved.musicHotkey.label, custom.musicHotkey.label);
    expect(saved.cardTransparency, .85);
  });
  for (final brightness in Brightness.values) {
    for (final transparency in [0.0, .65, 1.0]) {
      testWidgets(
          'wallpaper cards honor $transparency in $brightness, removal restores opacity',
          (tester) async {
        final base = ThemeData(brightness: brightness);
        late ThemeData actual;
        Widget content(String? path) => MaterialApp(
            theme: base,
            home: AppBackground(
                path: path,
                opacity: .8,
                cardTransparency: transparency,
                child: Builder(builder: (context) {
                  actual = Theme.of(context);
                  return const Card(child: Text('Readable'));
                })));
        await tester.pumpWidget(content('missing.png'));
        await tester.pumpAndSettle();
        expect(actual.cardTheme.color!.a, closeTo(1 - transparency, .005));
        expect(actual.cardTheme.surfaceTintColor, Colors.transparent);
        expect(find.text('Readable'), findsOneWidget);
        await tester.pumpWidget(content(null));
        await tester.pumpAndSettle();
        expect(actual.cardTheme.color, base.cardTheme.color);
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets(
      'recording suspends active shortcuts, cancel preserves settings, save applies new key',
      (tester) async {
    tester.view.physicalSize = const Size(1180, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = AppController()
      ..store = LocalStore.testing(NativeDatabase.memory());
    addTearDown(c.store.close);
    addTearDown(c.dispose);
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppController.native, (call) async {
      calls.add(call.method);
      return {'music': true, 'timer': true, 'accepted': true};
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppController.native, null));
    await tester.pumpWidget(MaterialApp(home: Home(c)));
    Future<void> record() async {
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('music-hotkey'));
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: field, matching: find.text('修改')));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await record();
    expect(find.text('Ctrl + Shift + M'), findsOneWidget);
    expect(calls, ['suspendHotkeys', 'resumeHotkeys']);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(c.settings.musicHotkey.label, HotkeyBinding.musicDefault.label);
    await record();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(c.settings.musicHotkey.label, 'Ctrl + Shift + M');
    expect(calls.last, 'registerHotkeys');
    expect(tester.takeException(), isNull);
  });
}
