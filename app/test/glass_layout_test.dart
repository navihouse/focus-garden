import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_garden/app_background.dart';
import 'package:focus_garden/app_controller.dart';
import 'package:focus_garden/automation_controller.dart';
import 'package:focus_garden/data/store.dart';
import 'package:focus_garden/domain/models.dart';
import 'package:focus_garden/garden_theme.dart';
import 'package:focus_garden/main.dart';
import 'automation_test.dart' show FixtureScraper;

void main() {
  for (final size in const [Size(1140, 820), Size(390, 844), Size(320, 640)]) {
    testWidgets('compact focus layout and collection details at $size',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = AppController()
        ..store = LocalStore.testing(NativeDatabase.memory());
      addTearDown(c.store.close);
      addTearDown(c.dispose);
      final now = DateTime.utc(2026, 12, 11, 4, 18);
      c.tasks = [
        TaskItem(
            id: 'a',
            name: '信号与系统任务',
            important: true,
            estimate: 3,
            due: DateTime.utc(2026, 12, 12),
            dueAt: DateTime.utc(2026, 12, 12, 4),
            modified: now),
        TaskItem(
            id: 'b',
            name: '数电模电实验',
            estimate: 2,
            due: DateTime.utc(2026, 12, 13),
            modified: now),
        TaskItem(
            id: 'c',
            name: '实验 8 负反馈放大电路',
            due: DateTime.utc(2026, 12, 28),
            modified: now),
        TaskItem(id: 'd', name: '整理课堂笔记', modified: now)
      ];
      c.automation = AutomationController(
          store: c.store,
          directory: Directory.systemTemp,
          tasks: () => c.tasks,
          serialize: (action) => action(),
          refreshTasks: c.refresh,
          runner: FixtureScraper(),
          supportsScraper: true)
        ..scrapeStatus = {
          'lastRunAt': now.toIso8601String(),
          'summary': '新增 3 个，更新 0 个，保留 0 个，忽略过期 0 个',
          'rows': [
            for (final task in c.tasks.take(3))
              <String, dynamic>{
                'outcome': '新增',
                'id': task.id,
                'title': task.name,
                'platform': 'chaoxing',
                'course': '课程任务',
              }
          ]
        };
      c.engine.start(
          id: 'sample',
          device: 'test',
          seconds: 1500,
          now: now,
          tick: 0,
          task: c.tasks.first);
      c.engine.pause(now.add(const Duration(seconds: 378)), 378000);
      final theme = size.width == 320 ? GardenTheme.dark : GardenTheme.light;
      await tester.pumpWidget(MaterialApp(theme: theme, home: Home(c)));
      await tester.pumpAndSettle();
      final timer = find.byKey(const ValueKey('focus-glass'));
      final tasks = find.byKey(const ValueKey('focus-task-panel'));
      expect(find.byType(GlassPanel), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('18:42'), findsOneWidget);
      expect(
          tester.widget<Text>(find.text('18:42')).style!.color, Colors.white);
      expect(find.text('继续计时').hitTestable(), findsOneWidget);
      if (size.width > 900) {
        expect(tester.getTopLeft(tasks).dx - tester.getTopRight(timer).dx, 16);
        expect(tester.getTopLeft(timer).dy, tester.getTopLeft(tasks).dy);
      } else {
        expect(tester.getTopLeft(tasks).dy,
            greaterThan(tester.getBottomLeft(timer).dy));
      }
      expect(find.text('新增 3 项任务'), findsOneWidget);
      await tester.tap(find.text('查看详情'));
      await tester.pumpAndSettle();
      expect(find.text('采集任务明细'), findsOneWidget);
      expect(find.text('新增 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
