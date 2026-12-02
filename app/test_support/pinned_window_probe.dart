// Build this entry point only for scripts/verify-pinned-window.py.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:focus_garden/app_controller.dart';
import 'package:focus_garden/data/store.dart';
import 'package:focus_garden/main.dart' show FocusApp;
import 'package:window_manager/window_manager.dart';

Future<void> main() async {
  final path = Platform.environment['FOCUS_PIN_PROBE_DIR'];
  if (path == null || Platform.environment['FOCUS_NATIVE_PROBE'] != '1') {
    throw StateError('An isolated pin probe directory is required');
  }
  final folder = Directory(path);
  Future<void> stage(String name) async {
    await WidgetsBinding.instance.endOfFrame;
    await File('${folder.path}/$name.ready').create();
    final reply = File('${folder.path}/$name.ack');
    final elapsed = Stopwatch()..start();
    while (!await reply.exists()) {
      if (elapsed.elapsed.inSeconds > 30) {
        throw TimeoutException('No host response for $name');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  try {
    WidgetsFlutterBinding.ensureInitialized();
    await windowManager.ensureInitialized();
    await windowManager.setTitle('Focus Garden glass probe $pid');
    await windowManager.setMinimumSize(const Size(460, 640));
    await windowManager.setSize(const Size(880, 660));
    await windowManager.center();
    // Only initialize what this test uses. No global shortcuts, media access,
    // user startup settings, real database or scheduled collection.
    final c = AppController()..store = LocalStore(File('$path/probe.sqlite'));
    c.engine.start(
        id: 'probe',
        device: 'probe',
        seconds: 1500,
        now: DateTime.now().toUtc(),
        tick: c.clock.elapsedMilliseconds);
    runApp(FocusApp(c));
    await windowManager.show();
    await stage('normal');
    await c.setFocusPinned(true);
    await stage('pinned');
    await c.setPinnedTransparency(0);
    await stage('opaque');
    await c.setPinnedTransparency(.70);
    await stage('transparent');
    await c.setFocusPinned(false);
    await stage('restored');
    await windowManager.maximize();
    await stage('maximized');
    await c.setFocusPinned(true);
    await stage('from-maximized');
    await c.setFocusPinned(false);
    await stage('restored-maximized');
    await windowManager.unmaximize();
    await stage('normal-again');
    if (!c.active || c.sessions.isNotEmpty) {
      throw StateError('Changing the window state interrupted the timer');
    }
    await c.store.close();
    exit(0);
  } catch (error, stack) {
    File('$path/error.json').writeAsStringSync(
        jsonEncode({'error': error.toString(), 'stack': stack.toString()}));
    exit(1);
  }
}
