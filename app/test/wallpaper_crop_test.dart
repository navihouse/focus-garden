import 'dart:ui' as ui;
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focus_garden/app_background.dart';
import 'package:focus_garden/app_controller.dart';
import 'package:focus_garden/data/store.dart';
import 'package:focus_garden/domain/models.dart';
import 'package:focus_garden/garden_theme.dart';
import 'package:focus_garden/main.dart';
import 'package:focus_garden/wallpaper.dart';
import 'package:focus_garden/wallpaper_crop.dart';

const _path = 'garden-test-fixture.png';
const _right = (left: .5, top: 0.0, right: 1.0, bottom: 1.0, free: true);
const _left = (left: 0.0, top: 0.0, right: .5, bottom: 1.0, free: true);

Future<void> _seed(String path) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xffe50000), BlendMode.src);
  canvas.drawRect(const Rect.fromLTWH(200, 0, 200, 200),
      Paint()..color = const Color(0xff008800));
  final picture = recorder.endRecording();
  final info = ImageInfo(image: picture.toImageSync(400, 200));
  picture.dispose();
  final key = await wallpaperImage(path).obtainKey(ImageConfiguration.empty);
  imageCache.putIfAbsent(
      key, () => OneFrameImageStreamCompleter(Future.value(info)));
}

class _Picker extends FilePicker {
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([PlatformFile(name: _path, path: _path, size: 200)]);
}

class _Import extends AppController {
  final discarded = <String>[];
  int imports = 0;
  @override
  Future<String> importBackground(String source) async {
    final path = 'test-${++imports}.png';
    await _seed(path);
    return path;
  }

  @override
  Future<void> discardUnusedBackground(String? path) async {
    if (path != null && path != settings.backgroundPath) {
      discarded.add(path);
      await wallpaperImage(path).evict();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('relative crop preserves the local image and validates legacy settings',
      () {
    const saved = Settings(backgroundPath: _path, backgroundCrop: _right);
    final data = saved.toJson();
    expect(Settings.fromJson(data).backgroundCrop, _right);
    final legacy = const Settings(backgroundPath: _path).toJson();
    expect(Settings.fromJson(legacy).backgroundCrop, isNull);
    for (final bad in [
      null,
      'oops',
      {},
      {'left': .1, 'top': .2, 'right': .05, 'bottom': 1},
      {'left': -.1, 'top': .2, 'right': 1, 'bottom': 1},
      {'left': 0, 'top': .2, 'right': double.nan, 'bottom': 1}
    ]) {
      expect(Settings.fromJson({...data, 'backgroundCrop': bad}).backgroundCrop,
          isNull);
    }
    expect(Settings.fromJson({...data, 'backgroundPath': null}).backgroundCrop,
        isNull);
  });

  test('crop handles stay inside the image and adapt to the window', () {
    for (final size in [
      const Size(1920, 1080),
      const Size(800, 1900),
      const Size(1, 1)
    ]) {
      for (final ratio in [1.8, .5, 1.0]) {
        final geometry = CropGeometry(size, ratio);
        final initial = geometry.selection(null);
        expect(initial.size.aspectRatio, closeTo(ratio, .00001));
        expect(
            geometry.selection(null, legacy: true),
            legacyWallpaperAlignment.inscribe(
                geometry.largest(ratio), Offset.zero & size));
        for (final handle in [
          Alignment.topLeft,
          Alignment.bottomLeft,
          Alignment.topRight,
          Alignment.bottomRight
        ]) {
          for (final delta in [
            const Offset(5000, 3100),
            const Offset(-5000, -3000),
            const Offset(16, -25)
          ]) {
            for (final free in [false, true]) {
              final rect = geometry.resize(initial, handle, delta, free: free);
              expect(rect.isEmpty, isFalse);
              expect(rect.left, greaterThanOrEqualTo(-1e-6));
              expect(rect.top, greaterThanOrEqualTo(-1e-6));
              expect(rect.right, lessThanOrEqualTo(size.width + 1e-6));
              expect(rect.bottom, lessThanOrEqualTo(size.height + 1e-6));
              if (!free) expect(rect.size.aspectRatio, closeTo(ratio, 1e-5));
            }
          }
        }
        final zoomed = geometry.scale(initial, 5, const Offset(9000, -999));
        expect(zoomed.right, closeTo(size.width, 1e-5));
        expect(zoomed.top, 0);
        final resized = CropGeometry(size, 1 / ratio)
            .selection(geometry.save(zoomed, false));
        expect(resized.size.aspectRatio, closeTo(1 / ratio, 1e-5));
      }
    }
  });

  void size(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  testWidgets('crop changes pixels and refreshes frost on the same file',
      (tester) async {
    size(tester, const Size(900, 600));
    await _seed(_path);
    final region = GlobalKey();
    Future<void> show(WallpaperCrop crop) async {
      await tester.pumpWidget(MaterialApp(
          home: RepaintBoundary(
              key: region,
              child: AppBackground(
                  path: _path,
                  crop: crop,
                  opacity: 1,
                  cacheBlur: true,
                  child: const SizedBox()))));
      await tester.pumpAndSettle();
    }

    Future<List<int>> sample() async {
      final renderer =
          region.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = renderer.toImageSync(pixelRatio: .1);
      final data = await tester.runAsync(() => image.toByteData());
      image.dispose();
      final i = (30 * 90 + 45) * 4;
      return data!.buffer.asUint8List().sublist(i, i + 3);
    }

    await show(_right);
    final old =
        tester.widget<GlassEffects>(find.byType(GlassEffects)).backdrop!.image;
    expect(await sample(), [0, 136, 0]);
    await show(_left);
    expect(old.debugDisposed, isTrue);
    expect(await sample(), [229, 0, 0]);
    await tester.pumpWidget(const SizedBox());
    await wallpaperImage(_path).evict();
  });

  for (final screen in [
    const Size(1140, 820),
    const Size(390, 844),
    const Size(736, 352),
    const Size(320, 568)
  ]) {
    testWidgets('drag, zoom, free crop, preview and reset at $screen',
        (tester) async {
      size(tester, screen);
      await _seed(_path);
      await tester.pumpWidget(MaterialApp(
          theme: GardenTheme.light,
          home: Builder(
              builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () => showDialog<WallpaperCrop>(
                          context: context,
                          builder: (_) =>
                              const WallpaperCropDialog(path: _path)),
                      child: const Text('open'))))));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final frame = find.byKey(const ValueKey('crop-frame'));
      Rect current() => tester.getRect(frame);
      expect(current().size.aspectRatio, closeTo(screen.aspectRatio, .001));
      final original = current();
      final slider = find.byKey(const ValueKey('crop-zoom'));
      tester.widget<Slider>(slider).onChanged!(1.6);
      await tester.pumpAndSettle();
      expect(current().width, lessThan(original.width));
      final before = current();
      await tester.dragFrom(before.center, const Offset(42, 5));
      await tester.pumpAndSettle();
      expect(current().center.dx, greaterThan(before.center.dx));
      final mouseBefore = current();
      await tester.sendEventToBinding(PointerScrollEvent(
          position: mouseBefore.center,
          scrollDelta: const Offset(0, -50),
          kind: PointerDeviceKind.mouse));
      await tester.pumpAndSettle();
      expect(current().width, lessThan(mouseBefore.width));
      await tester.tap(find.text('自由裁剪'));
      await tester.pumpAndSettle();
      final locked = current();
      await tester.dragFrom(locked.bottomRight, const Offset(-29, 0));
      await tester.pumpAndSettle();
      expect(current().size.aspectRatio,
          isNot(closeTo(locked.size.aspectRatio, .0001)));
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();
      expect(
          tester.widget<AppBackground>(find.byType(AppBackground)).crop?.free,
          true);
      await tester.tap(find.text('返回裁剪'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重置'));
      await tester.pumpAndSettle();
      expect(current(), original);
      final finger1 = await tester
          .startGesture(original.center - const Offset(30, 0), pointer: 11);
      final finger2 = await tester
          .startGesture(original.center + const Offset(30, 0), pointer: 12);
      for (var i = 0; i < 5; i++) {
        await finger1.moveBy(const Offset(-9, 0));
        await finger2.moveBy(const Offset(9, 0));
        await tester.pump();
      }
      await finger2.up();
      await finger1.up();
      await tester.pumpAndSettle();
      expect(current().width, lessThan(original.width));
      expect(current().size.aspectRatio, closeTo(screen.aspectRatio, .001));
      await tester.tap(find.text('应用裁剪'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await wallpaperImage(_path).evict();
    });
  }

  testWidgets(
      'pick, cancel, re-crop, save, reload, and remove keep the correct owned image',
      (tester) async {
    size(tester, const Size(1072, 820));
    FilePicker.platform = _Picker();
    final c = _Import()..store = LocalStore.testing(NativeDatabase.memory());
    addTearDown(c.store.close);
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
        theme: GardenTheme.dark,
        home:
            ListenableBuilder(listenable: c, builder: (_, child) => Home(c))));
    Future<void> press(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final choose = find.byKey(const ValueKey('choose-background'));
    final edit = find.byKey(const ValueKey('crop-background'));
    final settings = find.byTooltip('设置');
    await press(settings);
    await press(choose);
    await press(find.byTooltip('取消裁剪'));
    expect(c.discarded, ['test-1.png']);
    expect(find.byType(WallpaperThumbnail), findsNothing);
    await press(choose);
    await press(find.text('应用裁剪'));
    await press(edit);
    await press(find.text('自由裁剪'));
    await press(find.text('应用裁剪'));
    final draft =
        tester.widget<WallpaperThumbnail>(find.byType(WallpaperThumbnail)).crop;
    expect(draft?.free, true);
    expect(c.settings.backgroundPath, isNull);
    await press(find.text('保存'));
    expect(c.settings.backgroundPath, 'test-2.png');
    expect(c.settings.backgroundCrop, draft);
    expect(
        Settings.fromJson(asJson(await c.store.get('settings'))).backgroundCrop,
        draft);
    expect(
        tester.widget<AppBackground>(find.byType(AppBackground)).crop, draft);
    await press(settings);
    await press(edit);
    await press(find.text('重置'));
    await press(find.text('应用裁剪'));
    await press(find.text('取消'));
    expect(c.settings.backgroundCrop, draft);
    await press(settings);
    await press(find.byKey(const ValueKey('remove-background')));
    await press(find.text('保存'));
    expect(c.settings.backgroundCrop, isNull);
    expect(c.discarded, ['test-1.png', 'test-2.png']);
    expect(tester.takeException(), isNull);
  });
}
