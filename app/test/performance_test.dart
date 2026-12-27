import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_garden/app_background.dart';
import 'package:focus_garden/app_controller.dart';
import 'package:focus_garden/domain/models.dart';
import 'package:focus_garden/domain/reports.dart';
import 'package:focus_garden/domain/timer_engine.dart';
import 'package:focus_garden/garden_theme.dart';
import 'package:focus_garden/main.dart';
import 'package:focus_garden/music_library_page.dart';

class _AndroidController extends AppController {
  @override
  bool get android => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(
      () => messenger.setMockMethodCallHandler(AppController.native, null));

  test('idle and paused checks still poll suspend without refreshing the app',
      () async {
    var polls = 0, builds = 0, dials = 0;
    messenger.setMockMethodCallHandler(AppController.native, (call) async {
      expect(call.method, 'takeSuspend');
      polls++;
      return false;
    });
    final c = AppController();
    addTearDown(c.dispose);
    c.clock.stop();
    c.addListener(() => builds++);
    c.dialChanges.addListener(() => dials++);
    await c.checkTimer();
    c.engine.startRest(60, c.clock.elapsedMilliseconds);
    c.engine.pause(DateTime.now().toUtc(), c.clock.elapsedMilliseconds);
    await c.checkTimer();
    expect((polls, builds, dials), (2, 0, 0));
    await c.perform(() async => c.message = 'changed');
    expect(builds, 1);
    messenger.setMockMethodCallHandler(AppController.native,
        (_) async => throw PlatformException(code: 'FAIL'));
    await c.checkTimer();
    expect(c.message, contains('FAIL'));
    expect(builds, 2);
  });

  testWidgets('only the dial updates on a second boundary, including restore',
      (tester) async {
    messenger.setMockMethodCallHandler(
        AppController.native, (call) async => false);
    final c = AppController();
    addTearDown(c.dispose);
    c.clock.stop();
    void remaining(int ms) =>
        c.engine.startRest(60, c.clock.elapsedMilliseconds - (60000 - ms));
    remaining(60000);
    var builds = 0, dials = 0;
    c.dialChanges.addListener(() => dials++);
    await tester.pumpWidget(MaterialApp(
        home: ListenableBuilder(
            listenable: c,
            builder: (_, child) {
              builds++;
              return Home(c);
            })));
    expect(find.text('01:00'), findsOneWidget);
    await c.checkTimer();
    remaining(59500);
    await c.checkTimer();
    await tester.pump();
    expect((builds, dials), (1, 1));
    remaining(59000);
    await c.checkTimer();
    await tester.pump();
    expect(find.text('00:59'), findsOneWidget);
    expect((builds, dials), (1, 2));
    c.setDialVisible(false);
    remaining(32000);
    await c.checkTimer();
    expect(dials, 2);
    c.setDialVisible(true);
    await tester.pump();
    expect(find.text('00:32'), findsOneWidget);
    remaining(0);
    await c.checkTimer();
    await tester.pumpAndSettle();
    expect(c.phase, Phase.ended);
    expect(find.text('开始专注'), findsOneWidget);
    expect(builds, 2);
  });

  test('Android polling keeps playback and phase changes visible', () async {
    final c = _AndroidController();
    addTearDown(c.dispose);
    final state = <String, dynamic>{
      'phase': 'focus',
      'remainingMs': 24000,
      'durationMs': 60000
    };
    messenger.setMockMethodCallHandler(
        AppController.native, (_) async => state);
    var changes = 0, dials = 0;
    c.addListener(() => changes++);
    c.dialChanges.addListener(() => dials++);
    await c.checkTimer();
    state['remainingMs'] = 23000;
    await c.checkTimer();
    expect((changes, dials), (1, 2));
    state['musicPlaying'] = true;
    await c.checkTimer();
    expect(c.playing, isTrue);
    state['phase'] = 'paused';
    await c.checkTimer();
    expect((changes, dials), (3, 2));
  });

  final start = DateTime.utc(2026, 11, 2, 2);
  FocusSession session(int i, {int seconds = 60, bool completed = true}) {
    final end = start.add(Duration(seconds: seconds));
    return FocusSession(
        id: '$i',
        device: 'test',
        taskId: 'a',
        taskName: 'task $i',
        plannedSeconds: 60,
        started: start,
        ended: end,
        completed: completed,
        reason: completed ? 'completed' : 'early',
        spans: [TimeSpan(start, end)]);
  }

  test('new session snapshots invalidate task totals and reports', () {
    final c = AppController();
    addTearDown(c.dispose);
    final week = ReportPeriod(PeriodKind.week, start);
    c.sessions = [
      session(0),
      session(1, completed: false),
      session(2, seconds: 59, completed: false),
      session(3).withExcluded(true)
    ];
    expect(c.taskTotals('a'), (completed: 1, milliseconds: 120000));
    final report = c.reportFor(week);
    expect(c.reportFor(ReportPeriod(PeriodKind.week, start)), same(report));
    expect(report.milliseconds, 120000);
    c.sessions = [session(0).withExcluded(true)];
    expect(c.taskTotals('a'), (completed: 0, milliseconds: 0));
    expect(c.reportFor(week).milliseconds, 0);
  });

  testWidgets('long history builds only visible rows and keeps search working',
      (tester) async {
    final c = AppController()..sessions = List.generate(1000, session);
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: HistoryPage(c))));
    expect(find.textContaining('1000 条记录'), findsOneWidget);
    final list = tester.widget<SliverList>(find.byType(SliverList));
    expect(list.delegate, isA<SliverChildBuilderDelegate>());
    expect(find.byType(ListTile).evaluate().length, lessThan(30));
    await tester.enterText(find.byType(TextField), 'TASK 987');
    await tester.pump();
    expect(find.text('task 987'), findsOneWidget);
    expect(find.textContaining('1 条记录'), findsOneWidget);
  });

  testWidgets('desktop frost is shared, resized and released when disabled',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 660);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> show(double blur, {double transparency = .52}) async {
      await tester.pumpWidget(MaterialApp(
          theme: GardenTheme.dark,
          home: AppBackground(
              path: null,
              opacity: 1,
              glassBlur: blur,
              cardTransparency: transparency,
              cacheBlur: true,
              child: const Row(children: [
                Expanded(child: GlassPanel(child: Text('left'))),
                Expanded(child: GlassPanel(child: Text('right'))),
              ]))));
      await tester.pumpAndSettle();
    }

    GlassEffects effects() =>
        tester.widget<GlassEffects>(find.byType(GlassEffects));
    await show(15);
    final first = effects().backdrop!.image;
    expect(first.width, 250);
    expect(
        tester
            .widgetList<BackdropFilter>(find.byType(BackdropFilter))
            .every((filter) => !filter.enabled),
        isTrue);
    await show(15, transparency: .75);
    expect(effects().backdrop!.image, same(first));
    tester.view.physicalSize = const Size(1200, 680);
    await tester.pumpAndSettle();
    final resized = effects().backdrop!.image;
    expect(resized.width, 300);
    expect(first.debugDisposed, isTrue);
    await show(6);
    expect(resized.debugDisposed, isTrue);
    expect(effects().backdrop!.image.width, 600);
    await show(0);
    expect(effects().backdrop, isNull);
    await show(15, transparency: 0);
    expect(effects().backdrop, isNull);
  });

  testWidgets(
      'scrolling and theme changes reuse then replace the frost texture',
      (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Future<void> show(ThemeData theme) async {
      await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: AppBackground(
              path: null,
              opacity: 1,
              cacheBlur: true,
              child: ListView.builder(
                controller: scroll,
                itemCount: 50,
                itemBuilder: (_, index) => GlassPanel(
                    child: SizedBox(height: 150, child: Text('row $index'))),
              ))));
      await tester.pumpAndSettle();
    }

    GlassEffects effects() =>
        tester.widget<GlassEffects>(find.byType(GlassEffects));
    await show(GardenTheme.light);
    final first = effects().backdrop!.image;
    scroll.jumpTo(1580);
    await tester.pumpAndSettle();
    expect(effects().backdrop!.image, same(first));
    expect(find.text('row 11'), findsOneWidget);
    await show(GardenTheme.dark);
    expect(first.debugDisposed, isTrue);
    final second = effects().backdrop!.image;
    await tester.pumpWidget(const SizedBox.shrink());
    expect(second.debugDisposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('music library builds visible tracks on demand', (tester) async {
    final c = AppController()
      ..tracks = List.generate(1000,
          (i) => {'id': 'song$i', 'name': 'Track $i', 'path': 'test/$i.mp3'});
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MusicLibraryPage(c,
                playerBuilder: () => const Text('Player')))));
    final rows = find.byType(ListTile);
    expect(rows.evaluate().length, lessThan(30));
    expect(find.text('Track 999'), findsNothing);
    final list = find
        .ancestor(of: find.text('Player'), matching: find.byType(ListView))
        .first;
    final sliver =
        find.descendant(of: list, matching: find.byType(SliverList)).first;
    expect(tester.widget<SliverList>(sliver).delegate,
        isA<SliverChildBuilderDelegate>());
    await tester.drag(list, const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(rows, findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
