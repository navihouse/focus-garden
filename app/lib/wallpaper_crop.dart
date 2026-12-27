import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'app_background.dart';
import 'domain/models.dart';
import 'garden_theme.dart';
import 'wallpaper.dart';

class WallpaperThumbnail extends StatelessWidget {
  const WallpaperThumbnail(
      {super.key,
      required this.path,
      required this.crop,
      required this.onEdit});
  final String path;
  final WallpaperCrop? crop;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: AspectRatio(
                aspectRatio: MediaQuery.sizeOf(context).aspectRatio,
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: GestureDetector(
                      onTap: onEdit,
                      child: WallpaperFrame(
                          crop: crop,
                          child: Image(
                              image: wallpaperImage(path),
                              key: ValueKey(path),
                              fit: BoxFit.cover,
                              alignment: legacyWallpaperAlignment,
                              semanticLabel: '背景取景预览，点击重新裁剪',
                              errorBuilder: (_, error, stack) => const SizedBox(
                                  width: 280,
                                  height: 130,
                                  child: Center(child: Text('图片不可用，请重新选择'))))),
                    )),
              ))));
}

/// All geometry lives in decoded image coordinates. Only relative edges are
/// saved so reopening on another screen never requires a second image file.
class CropGeometry {
  const CropGeometry(this.image, this.windowRatio);
  final Size image;
  final double windowRatio;
  static const maxZoom = 8.0;

  Size largest(double ratio) =>
      applyBoxFit(BoxFit.contain, Size(ratio, 1), image).destination;

  Rect fit(Offset center, Size size) {
    final width = math.min(size.width, image.width);
    final height = math.min(size.height, image.height);
    return Rect.fromLTWH(
        (center.dx - width / 2).clamp(0.0, image.width - width),
        (center.dy - height / 2).clamp(0.0, image.height - height),
        width,
        height);
  }

  Rect selection(WallpaperCrop? saved, {bool legacy = false}) {
    if (saved == null) {
      return (legacy ? legacyWallpaperAlignment : Alignment.center)
          .inscribe(largest(windowRatio), Offset.zero & image);
    }
    final rect = Rect.fromLTRB(
        saved.left * image.width,
        saved.top * image.height,
        saved.right * image.width,
        saved.bottom * image.height);
    if (saved.free || (rect.size.aspectRatio - windowRatio).abs() < 1e-6) {
      return rect;
    }
    // Match the central area the app shows after a window resize.
    return Alignment.center.inscribe(
        applyBoxFit(BoxFit.contain, Size(windowRatio, 1), rect.size)
            .destination,
        rect);
  }

  WallpaperCrop save(Rect rect, bool free) => (
        left: (rect.left / image.width).clamp(0.0, 1.0),
        top: (rect.top / image.height).clamp(0.0, 1.0),
        right: (rect.right / image.width).clamp(0.0, 1.0),
        bottom: (rect.bottom / image.height).clamp(0.0, 1.0),
        free: free
      );

  double zoom(Rect rect) => largest(rect.size.aspectRatio).width / rect.width;

  Rect scale(Rect rect, double zoom, Offset center) =>
      fit(center, largest(rect.size.aspectRatio) / zoom.clamp(1.0, maxZoom));

  Rect resize(Rect rect, Alignment corner, Offset delta, {required bool free}) {
    final anchor = (-corner).withinRect(rect);
    final point = corner.withinRect(rect) + delta;
    final maxW = corner.x > 0 ? image.width - anchor.dx : anchor.dx;
    final maxH = corner.y > 0 ? image.height - anchor.dy : anchor.dy;
    final w = (point.dx - anchor.dx) * corner.x,
        h = (point.dy - anchor.dy) * corner.y;
    late Size size;
    if (free) {
      final minimum = math.min(image.shortestSide / maxZoom, rect.shortestSide);
      size = Size(w.clamp(math.min(minimum, maxW), maxW),
          h.clamp(math.min(minimum, maxH), maxH));
    } else {
      final base = largest(windowRatio);
      final limit = math.min(maxW / base.width, maxH / base.height);
      final ratio = (w * base.width + h * base.height) /
          (base.width * base.width + base.height * base.height);
      size = base * ratio.clamp(math.min(1 / maxZoom, limit), limit);
    }
    return Rect.fromPoints(
        anchor, anchor + Offset(corner.x * size.width, corner.y * size.height));
  }
}

class WallpaperCropDialog extends StatefulWidget {
  const WallpaperCropDialog(
      {super.key,
      required this.path,
      this.initial,
      this.legacy = false,
      this.opacity = 1,
      this.theme = 'system'});
  final String path, theme;
  final WallpaperCrop? initial;
  final bool legacy;
  final double opacity;
  @override
  State<WallpaperCropDialog> createState() => _WallpaperCropDialogState();
}

class _WallpaperCropDialogState extends State<WallpaperCropDialog> {
  late WallpaperCrop? _draft = widget.initial;
  late bool _legacy = widget.legacy;
  late final ImageStream _stream;
  late final ImageStreamListener _listener;
  ImageInfo? _photo;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _stream = wallpaperImage(widget.path).resolve(ImageConfiguration.empty);
    _listener = ImageStreamListener((info, _) {
      _photo?.dispose();
      setState(() => _photo = info);
    },
        onError: (Object _, StackTrace? stack) =>
            setState(() => _failed = true));
    _stream.addListener(_listener);
  }

  @override
  void dispose() {
    _stream.removeListener(_listener);
    _photo?.dispose();
    super.dispose();
  }

  void _preview(WallpaperCrop crop) {
    final dark = switch (widget.theme) {
      'dark' => true,
      'light' => false,
      _ => MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    showDialog<void>(
        context: context,
        useSafeArea: false,
        builder: (ctx) => Theme(
              data: dark ? GardenTheme.dark : GardenTheme.light,
              child: AppBackground(
                  path: widget.path,
                  crop: crop,
                  opacity: widget.opacity,
                  child: SafeArea(
                      child: Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: FilledButton.icon(
                                icon: const Icon(Icons.crop),
                                label: const Text('返回裁剪'),
                                onPressed: () => Navigator.pop(ctx)),
                          )))),
            ));
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final photo = _photo?.image;
    final compact = screen.height < 460;
    final free = _draft?.free ?? false;
    final geometry = photo == null
        ? null
        : CropGeometry(Size(photo.width.toDouble(), photo.height.toDouble()),
            screen.aspectRatio);
    final rect = geometry?.selection(_draft, legacy: _legacy);
    void select(Rect next, {bool? unlocked}) => setState(() {
          _legacy = false;
          _draft = geometry!.save(next, unlocked ?? free);
        });
    final zoom = rect == null
        ? 1.0
        : geometry!.zoom(rect).clamp(1.0, CropGeometry.maxZoom);
    return Theme(
        data: GardenTheme.dark,
        child: Dialog.fullscreen(
          backgroundColor: const Color(0xff101b25),
          child: SafeArea(
              child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(children: [
              Row(children: [
                IconButton(
                    tooltip: '取消裁剪',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close)),
                const Expanded(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text('裁剪背景',
                            style: TextStyle(
                                fontSize: 20, fontWeight: FontWeight.bold)))),
                TextButton.icon(
                    key: const ValueKey('crop-reset'),
                    onPressed: rect == null
                        ? null
                        : () => setState(() {
                              _legacy = false;
                              _draft = null;
                            }),
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('重置')),
              ]),
              if (rect == null || geometry == null || photo == null)
                Expanded(
                    child: Center(
                        child: _failed
                            ? const Text('图片不可用，请重新选择')
                            : const CircularProgressIndicator()))
              else ...[
                Expanded(
                    child: ColoredBox(
                        color: const Color(0xff08121c),
                        child: _CropCanvas(
                            photo: _photo!,
                            geometry: geometry,
                            rect: rect,
                            free: free,
                            onChanged: select))),
                if (!compact)
                  Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                          free ? '拖动四角自由裁剪，铺满窗口时会居中取景' : '拖动选框移动，拖动四角、滚轮或双指缩放',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 13, color: Colors.white70))),
                ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 590),
                    child: Row(children: [
                      const Icon(Icons.zoom_out, size: 20),
                      Expanded(
                          child: Slider(
                              key: const ValueKey('crop-zoom'),
                              min: 1,
                              max: CropGeometry.maxZoom,
                              value: zoom,
                              semanticFormatterCallback: (v) =>
                                  '缩放 ${(v * 100).round()}%',
                              onChanged: (v) => select(
                                  geometry.scale(rect, v, rect.center)))),
                      const Icon(Icons.zoom_in, size: 20),
                      SizedBox(
                          width: 62,
                          child: Text('${(zoom * 100).round()}%',
                              textAlign: TextAlign.right)),
                    ])),
                Padding(
                    padding: EdgeInsets.only(bottom: compact ? 4 : 12),
                    child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 18,
                        runSpacing: 6,
                        children: [
                          FittedBox(
                              fit: BoxFit.scaleDown,
                              child: SegmentedButton<bool>(
                                  segments: const [
                                    ButtonSegment(
                                        value: false, label: Text('窗口比例')),
                                    ButtonSegment(
                                        value: true, label: Text('自由裁剪')),
                                  ],
                                  selected: {
                                    free
                                  },
                                  onSelectionChanged: (values) {
                                    final unlocked = values.single;
                                    select(
                                        unlocked
                                            ? rect
                                            : geometry.fit(
                                                rect.center,
                                                geometry.largest(
                                                        screen.aspectRatio) /
                                                    zoom),
                                        unlocked: unlocked);
                                  })),
                          FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OutlinedButton.icon(
                                        key: const ValueKey('crop-preview'),
                                        onPressed: () =>
                                            _preview(geometry.save(rect, free)),
                                        icon: const Icon(
                                            Icons.visibility_outlined),
                                        label: const Text('预览')),
                                    const SizedBox(width: 10),
                                    FilledButton.icon(
                                        key: const ValueKey('crop-apply'),
                                        onPressed: () => Navigator.pop(
                                            context, geometry.save(rect, free)),
                                        icon: const Icon(Icons.check),
                                        label: const Text('应用裁剪')),
                                  ])),
                        ])),
              ],
            ]),
          )),
        ));
  }
}

class _CropCanvas extends StatefulWidget {
  const _CropCanvas(
      {required this.photo,
      required this.geometry,
      required this.rect,
      required this.free,
      required this.onChanged});
  final ImageInfo photo;
  final CropGeometry geometry;
  final Rect rect;
  final bool free;
  final ValueChanged<Rect> onChanged;

  @override
  State<_CropCanvas> createState() => _CropCanvasState();
}

const _corners = [
  Alignment.topLeft,
  Alignment.topRight,
  Alignment.bottomLeft,
  Alignment.bottomRight
];

class _CropCanvasState extends State<_CropCanvas> {
  Offset? _down;
  Rect? _start;
  Offset? _origin;
  Alignment? _handle;
  int _pointers = 0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        final geometry = widget.geometry;
        final available =
            Size(math.max(1, size.width - 36), math.max(1, size.height - 36));
        final photoRect = Alignment.center.inscribe(
            applyBoxFit(BoxFit.contain, geometry.image, available).destination,
            Offset.zero & size);
        final factor = photoRect.width / geometry.image.width;
        final selection = (photoRect.topLeft + widget.rect.topLeft * factor) &
            (widget.rect.size * factor);
        void begin(Offset point, int count) {
          _origin = point;
          _pointers = count;
          _start = widget.rect;
          _handle = null;
          if (count != 1) return;
          var radius = math.min(23.0, selection.longestSide * .42);
          for (final corner in _corners) {
            final distance = (corner.withinRect(selection) - point).distance;
            if (distance < radius) {
              radius = distance;
              _handle = corner;
            }
          }
        }

        void change(ScaleUpdateDetails event) {
          if (_pointers != event.pointerCount || _start == null) {
            begin(event.localFocalPoint, event.pointerCount);
            return;
          }
          final delta = (event.localFocalPoint - _origin!) / factor;
          final initial = _start!;
          if (_handle != null) {
            widget.onChanged(
                geometry.resize(initial, _handle!, delta, free: widget.free));
          } else if (event.scale == 1) {
            widget
                .onChanged(geometry.fit(initial.center + delta, initial.size));
          } else {
            widget.onChanged(geometry.scale(initial,
                geometry.zoom(initial) * event.scale, initial.center + delta));
          }
        }

        return Listener(
          // On a small selection a finger can pass a handle before the
          // scale recognizer wins the gesture. Hit-test the contact point.
          onPointerDown: (event) => _down = event.localPosition,
          onPointerUp: (_) => _down = null,
          onPointerCancel: (_) => _down = null,
          onPointerSignal: (event) {
            if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
              GestureBinding.instance.pointerSignalResolver.register(event,
                  (_) {
                final scale = math.exp(-event.scrollDelta.dy / 650);
                widget.onChanged(geometry.scale(widget.rect,
                    geometry.zoom(widget.rect) * scale, widget.rect.center));
              });
            }
          },
          child: GestureDetector(
            key: const ValueKey('crop-canvas'),
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTapUp: (d) {
              if (photoRect.contains(d.localPosition) &&
                  !selection.contains(d.localPosition)) {
                widget.onChanged(geometry.fit(
                    (d.localPosition - photoRect.topLeft) / factor,
                    widget.rect.size));
              }
            },
            onScaleStart: (e) => begin(
                e.pointerCount == 1
                    ? _down ?? e.localFocalPoint
                    : e.localFocalPoint,
                e.pointerCount),
            onScaleUpdate: change,
            onScaleEnd: (_) => _start = null,
            child: Stack(fit: StackFit.expand, children: [
              Positioned.fromRect(
                  rect: photoRect,
                  child: RepaintBoundary(
                      child: RawImage(
                          image: widget.photo.image, fit: BoxFit.fill))),
              CustomPaint(painter: _CropOverlay(selection)),
              Positioned.fromRect(
                  rect: selection,
                  child: const MouseRegion(
                      key: ValueKey('crop-frame'),
                      cursor: SystemMouseCursors.move)),
              for (final corner in _corners)
                Positioned.fromRect(
                    rect: Rect.fromCenter(
                        center: corner.withinRect(selection),
                        width: math.min(36, selection.width * .8),
                        height: math.min(36, selection.height * .8)),
                    child: MouseRegion(
                        cursor: corner.x == corner.y
                            ? SystemMouseCursors.resizeUpLeftDownRight
                            : SystemMouseCursors.resizeUpRightDownLeft)),
            ]),
          ),
        );
      });
}

class _CropOverlay extends CustomPainter {
  const _CropOverlay(this.frame);
  final Rect frame;
  @override
  void paint(Canvas canvas, Size size) {
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(frame);
    canvas.drawPath(mask, Paint()..color = const Color(0x99020a10));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white54;
    for (final fraction in [1 / 3, 2 / 3]) {
      final x = frame.left + frame.width * fraction;
      final y = frame.top + frame.height * fraction;
      canvas.drawLine(Offset(x, frame.top), Offset(x, frame.bottom), line);
      canvas.drawLine(Offset(frame.left, y), Offset(frame.right, y), line);
    }
    canvas.drawRect(
        frame,
        line
          ..color = Colors.white
          ..strokeWidth = 1.5);
    final length = math.min(19.0, frame.shortestSide * .23);
    for (final corner in _corners) {
      final point = corner.withinRect(frame);
      final handle = Path()
        ..moveTo(point.dx - corner.x * length, point.dy)
        ..lineTo(point.dx, point.dy)
        ..lineTo(point.dx, point.dy - corner.y * length);
      canvas.drawPath(
          handle,
          line
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 6
            ..color = Colors.black45);
      canvas.drawPath(
          handle,
          line
            ..strokeWidth = 4
            ..color = GardenTheme.mint);
    }
  }

  @override
  bool shouldRepaint(_CropOverlay oldDelegate) => oldDelegate.frame != frame;
}
