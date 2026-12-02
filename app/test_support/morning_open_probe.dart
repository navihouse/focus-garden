// Build this entry point for the Windows first-open / tray regression check.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:focus_garden/app_controller.dart';
import 'package:focus_garden/automation_controller.dart';
import 'package:focus_garden/data/store.dart';
import 'package:focus_garden/domain/automation.dart';
import 'package:focus_garden/domain/models.dart';
import 'package:focus_garden/main.dart' show FocusApp, Home;
import 'package:focus_garden/study_scraper.dart';

Element? matching(bool Function(Widget) test) {
  Element? found;
  void visit(Element element) {
    if (test(element.widget)) found = element;
    if (found == null) element.visitChildElements(visit);
  }

  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root);
  return found;
}

Future<void> waitFor(bool Function() ready) async {
  final watch = Stopwatch()..start();
  while (!ready()) {
    if (watch.elapsed > const Duration(seconds: 10)) {
      throw TimeoutException('Timed out waiting for the visible daily brief');
    }
    await Future<void>.delayed(const Duration(milliseconds: 80));
  }
}

Future<void> main() async {
  final path = Platform.environment['FOCUS_MORNING_PROBE_DIR'];
  final mode = Platform.environment['FOCUS_MORNING_PROBE_MODE'];
  if (!Platform.isWindows ||
      path == null ||
      Platform.environment['FOCUS_NATIVE_PROBE'] != '1' ||
      !{'tray', 'reopen', 'cold'}.contains(mode)) {
    throw StateError(
        'An isolated Windows morning probe directory and mode are required');
  }
  final folder = Directory(path);
  final diagnostics = <String, Object?>{};
  try {
    WidgetsFlutterBinding.ensureInitialized();
    await windowManager.ensureInitialized();
    await windowManager.setTitle('Focus Garden morning probe $pid');
    final c = AppController()
      ..store = LocalStore(File('$path/test.sqlite'))
      ..dataDirectory = folder;
    final now = DateTime.utc(2026, 12, mode == 'cold' ? 3 : 2, 1);
    await c.store
        .task(TaskItem(id: 'demo', name: '示例练习', due: now, modified: now));
    await c.refresh();
    final service = AutomationController(
        store: c.store,
        directory: folder,
        tasks: () => c.tasks,
        serialize: (action) => action(),
        refreshTasks: c.refresh,
        runner: PythonStudyScraperRunner(),
        supportsScraper: false,
        now: () => now,
        initialSettings: const AutomationSettings(morningEnabled: true));
    await service.initialize();
    c.automation = service;
    await service.checkSchedule();
    runApp(FocusApp(c));
    bool dialogOpen() => matching((w) => w is AlertDialog) != null;
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mode == 'tray') {
      if (await windowManager.isVisible() ||
          dialogOpen() ||
          !service.hasUnread) {
        throw StateError('Hidden autostart consumed the reminder');
      }
      // Use the real production tray handler, which restores the native HWND.
      final app = matching((w) => w is FocusApp) as StatefulElement;
      (app.state as TrayListener).onTrayIconMouseDown();
    }
    if (mode == 'reopen') {
      if (dialogOpen() || service.messages.first.unread) {
        throw StateError('The same-day restart repeated the reminder');
      }
    } else {
      try {
        await waitFor(dialogOpen);
      } on TimeoutException {
        final home = matching((w) => w is Home)?.widget as Home?;
        diagnostics.addAll({
          'visible': await windowManager.isVisible(),
          'focused': await windowManager.isFocused(),
          'minimized': await windowManager.isMinimized(),
          'lifecycle': WidgetsBinding.instance.lifecycleState?.name,
          'foreground': home?.foreground.value,
          'eligible': service.needsMorningOnOpen,
          'unread': service.hasUnread,
          'pinned': c.focusPinned,
          'home': home != null,
        });
        rethrow;
      }
      await waitFor(() => !service.hasUnread);
      if (matching((w) => w is Text && w.data == '示例练习') == null) {
        throw StateError('Task detail missing from automatic brief');
      }
      Navigator.of(matching((w) => w is AlertDialog)!).pop();
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await windowManager.hide();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await windowManager.show();
      await windowManager.focus();
      await Future<void>.delayed(const Duration(seconds: 1));
      if (dialogOpen()) {
        throw StateError('Showing the window repeated the reminder');
      }
    }
    await c.store.close();
    File('$path/$mode.json')
        .writeAsStringSync(jsonEncode({'mode': mode, 'ok': true}));
    exit(0);
  } catch (e, stack) {
    File('$path/$mode.json').writeAsStringSync(jsonEncode({
      'ok': false,
      'error': e.toString(),
      'stack': stack.toString(),
      ...diagnostics
    }));
    exit(1);
  }
}
