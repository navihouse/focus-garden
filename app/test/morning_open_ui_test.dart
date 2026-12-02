import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_garden/app_controller.dart';
import 'package:focus_garden/automation_controller.dart';
import 'package:focus_garden/data/store.dart';
import 'package:focus_garden/domain/automation.dart';
import 'package:focus_garden/domain/models.dart';
import 'package:focus_garden/main.dart';
import 'package:focus_garden/task_editor.dart';

import 'automation_test.dart' show FixtureScraper;

void main() {
  late AppController app;
  late AutomationController service;
  late LocalStore store;
  late DateTime now;
  late ValueNotifier<bool> foreground;
  const today = '2026-12-02';

  Future<void> loadApp() async {
    app = AppController()..store = store;
    await app.refresh();
    service = AutomationController(
        store: store,
        directory: Directory.systemTemp,
        tasks: () => app.tasks,
        serialize: (action) => action(),
        refreshTasks: app.refresh,
        runner: FixtureScraper(),
        supportsScraper: false,
        now: () => now);
    await service.initialize();
    app.automation = service;
  }

  setUp(() async {
    foreground = ValueNotifier(true);
    // 07:45 Beijing time, before the default 08:00 delivery.
    now = DateTime.utc(2026, 12, 1, 23, 45);
    store = LocalStore.testing(NativeDatabase.memory());
    await store.put('automation.settings',
        const AutomationSettings(morningEnabled: true).toJson());
    for (final task in [
      TaskItem(
          id: 'due',
          name: '本日任务',
          due: DateTime.utc(2026, 12, 2),
          modified: now),
      TaskItem(
          id: 'late',
          name: '逾期示例',
          due: DateTime.utc(2026, 12, 1),
          modified: now),
      TaskItem(
          id: 'done',
          name: '昨日完成示例',
          status: 'done',
          completedAt: DateTime.utc(2026, 12, 1, 9),
          modified: now),
    ]) {
      await store.task(task);
    }
    await loadApp();
  });
  tearDown(() async {
    app.dispose();
    foreground.dispose();
    await store.close();
  });

  Future<void> mountHome(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ListenableBuilder(
            listenable: Listenable.merge([app, service]),
            builder: (_, child) => Home(app, foreground: foreground))));
    await tester.pumpAndSettle();
  }

  Finder detail([String day = today]) =>
      find.byKey(ValueKey('morning-detail-$day'));

  Future<void> settleUntil(WidgetTester tester, bool Function() ready) async {
    for (int i = 0; i < 50 && !ready(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(ready(), isTrue, reason: service.error);
  }

  Future<void> closeDetail(WidgetTester tester) async {
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'early foreground opens full preview; scheduled delivery stays unread',
      (tester) async {
    await mountHome(tester);
    await settleUntil(tester, () => detail().evaluate().isNotEmpty);
    for (final title in ['今日截止 · 1', '昨日完成 · 1', '昨日未完成 · 1']) {
      expect(find.descendant(of: detail(), matching: find.text(title)),
          findsOneWidget);
    }
    expect(service.messages, isEmpty);
    final openTask =
        find.descendant(of: detail(), matching: find.byTooltip('查看任务')).first;
    await tester.tap(openTask);
    await tester.pumpAndSettle();
    expect(find.byType(TaskEditor), findsOneWidget);
    expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('task-name')))
            .controller!
            .text,
        '本日任务');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await closeDetail(tester);

    // The scheduled snapshot must reflect work added after the preview.
    await store.task(TaskItem(
        id: 'new',
        name: '临时新增任务',
        due: DateTime.utc(2026, 12, 2),
        modified: now));
    await app.refresh();
    now = DateTime.utc(2026, 12, 2, 0, 5);
    await service.checkSchedule();
    foreground.value = false;
    await tester.pumpAndSettle();
    foreground.value = true;
    await tester.pumpAndSettle();
    expect(detail(), findsNothing);
    expect(service.messages.single.dueToday, hasLength(2));
    expect(service.hasUnread, isTrue);
    await tester.tap(find.text('AUTO').last);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('auto-message-2026-12-02'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await settleUntil(
        tester, () => detail().evaluate().isNotEmpty && !service.hasUnread);
    expect(find.descendant(of: detail(), matching: find.text('临时新增任务')),
        findsOneWidget);
    await closeDetail(tester);
  });

  testWidgets(
      'hidden launch defers a delivered message until full window is visible',
      (tester) async {
    foreground.value = false;
    now = DateTime.utc(2026, 12, 2, 2);
    await service.checkSchedule();
    final sentAt = service.messages.single.generatedAt;
    await mountHome(tester);
    expect(detail(), findsNothing);
    expect(service.hasUnread, isTrue);
    app.focusPinned = true;
    foreground.value = true;
    await tester.pumpAndSettle();
    expect(detail(), findsNothing);
    expect(service.hasUnread, isTrue);
    app.focusPinned = false;
    await app.refresh();
    await settleUntil(
        tester, () => detail().evaluate().isNotEmpty && !service.hasUnread);
    expect(service.messages.single.generatedAt, sentAt);
    await closeDetail(tester);
  });

  testWidgets(
      'same-day restart remembers preview; next Beijing date opens again',
      (tester) async {
    await mountHome(tester);
    await settleUntil(tester, () => detail().evaluate().isNotEmpty);
    await closeDetail(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    app.dispose();
    await loadApp();
    await mountHome(tester);
    expect(detail(), findsNothing);
    // A backgrounded phone may not render a frame between pause and resume.
    foreground.value = false;
    now = DateTime.utc(2026, 12, 2, 16, 1); // 00:01 the following Beijing day.
    foreground.value = true;
    await tester.pumpAndSettle();
    await settleUntil(tester, () => detail('2026-12-03').evaluate().isNotEmpty);
    expect(service.messages, isEmpty);
    await closeDetail(tester);
  });

  testWidgets('reading today manually counts as the daily presentation',
      (tester) async {
    await service
        .saveSettings(service.settings.copyWith({'morningEnabled': false}));
    await service.generateMorning();
    await mountHome(tester);
    expect(detail(), findsNothing);
    await tester.tap(find.text('AUTO').last);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('auto-message-2026-12-02'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await settleUntil(
        tester, () => detail().evaluate().isNotEmpty && !service.hasUnread);
    await closeDetail(tester);
    foreground.value = false;
    await tester.pumpAndSettle();
    await service
        .saveSettings(service.settings.copyWith({'morningEnabled': true}));
    foreground.value = true;
    await tester.pumpAndSettle();
    expect(detail(), findsNothing);
  });

  testWidgets(
      'disabled daily delivery stays quiet; manual historical details defer today',
      (tester) async {
    await service
        .saveSettings(service.settings.copyWith({'morningEnabled': false}));
    now = DateTime.utc(2026, 12, 1, 0);
    await service.generateMorning();
    now = DateTime.utc(2026, 12, 2, 1);
    await mountHome(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(service.messages.map((m) => m.day), ['2026-12-01']);
    await tester.tap(find.text('AUTO').last);
    await tester.pumpAndSettle();
    final oldRow = find.byKey(const ValueKey('auto-message-2026-12-01'));
    await tester.ensureVisible(oldRow);
    await tester.pumpAndSettle();
    await tester.tap(oldRow);
    await settleUntil(tester, () => detail('2026-12-01').evaluate().isNotEmpty);
    foreground.value = false;
    await tester.pumpAndSettle();
    await service
        .saveSettings(service.settings.copyWith({'morningEnabled': true}));
    foreground.value = true;
    await tester.pumpAndSettle();
    expect(detail('2026-12-01'), findsOneWidget);
    expect(detail(), findsNothing);
    await closeDetail(tester);
    await settleUntil(tester, () => detail().evaluate().isNotEmpty);
    expect(find.byType(AlertDialog), findsOneWidget);
    await closeDetail(tester);
  });
}
