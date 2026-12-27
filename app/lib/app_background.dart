import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'domain/models.dart';
import 'wallpaper.dart';

typedef FrostedBackdrop = ({ui.Image image, RenderBox source});

/// Align the desktop columns with the navigation rail, including when
/// the available content is too narrow to show two columns.
EdgeInsets gardenPageInsets(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= 850
        ? const EdgeInsets.fromLTRB(16, 0, 16, 16)
        : const EdgeInsets.fromLTRB(12, 2, 12, 10);

/// The settings preview can override the saved values without changing
/// the rest of the app until the user saves the dialog.
class GlassEffects extends InheritedWidget {
  final double transparency;
  final double blur;
  final bool hasWallpaper;
  final FrostedBackdrop? backdrop;
  final bool liveBlur;
  const GlassEffects({
    super.key,
    required this.transparency,
    required this.blur,
    required this.hasWallpaper,
    this.backdrop,
    this.liveBlur = true,
    required super.child,
  });

  @override
  bool updateShouldNotify(GlassEffects oldWidget) =>
      transparency != oldWidget.transparency ||
      blur != oldWidget.blur ||
      hasWallpaper != oldWidget.hasWallpaper ||
      backdrop != oldWidget.backdrop ||
      liveBlur != oldWidget.liveBlur;
}

ThemeData wallpaperTheme(ThemeData base, double transparency) => base.copyWith(
      cardTheme: base.cardTheme.copyWith(
        color: base.colorScheme.surfaceContainerLow
            .withValues(alpha: 1 - transparency.clamp(0, 1)),
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
      ),
    );

/// Desktop panels sample the same frost texture. Previews and overlays
/// can still filter their immediate surroundings with the grouped filter.
class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final double radius;
  const GlassPanel(
      {super.key,
      required this.child,
      this.margin,
      this.padding,
      this.radius = 26});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final curve = BorderRadius.circular(radius);
    final night = theme.brightness == Brightness.dark;
    final effects = context.dependOnInheritedWidgetOfExactType<GlassEffects>();
    final blur = effects?.blur ?? Settings.defaultGlassBlur;
    final transparency =
        effects?.transparency ?? Settings.defaultCardTransparency;
    final backdrop = effects?.backdrop;
    final tint = theme.colorScheme.surfaceContainerLow
        .withValues(alpha: 1 - transparency);
    // Keep a fixed contrast layer so moving the slider reveals the
    // background proportionally. A photo may have much brighter highlights
    // than the built-in night landscape.
    final shade = Colors.black.withValues(
        alpha: effects?.hasWallpaper == true ? .55 : (night ? .14 : .48));
    final fill = Color.alphaBlend(tint, shade);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: curve,
        boxShadow: const [
          BoxShadow(
              color: Color(0x260c1422),
              blurRadius: 15,
              offset: Offset(0, 5),
              blurStyle: BlurStyle.outer)
        ],
      ),
      child: ClipRRect(
        borderRadius: curve,
        child: _PanelBackground(
            backdrop: backdrop,
            scroll:
                backdrop == null ? null : Scrollable.maybeOf(context)?.position,
            child: BackdropFilter.grouped(
              filter: ui.ImageFilter.blur(
                  sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp),
              enabled:
                  (effects?.liveBlur ?? true) && blur > 0 && transparency > 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: curve,
                  gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.alphaBlend(
                            Colors.white.withValues(alpha: night ? .055 : .09),
                            fill),
                        fill,
                        Color.alphaBlend(const Color(0x08ebf5ff), fill)
                      ],
                      stops: const [
                        0,
                        .47,
                        1
                      ]),
                  border: Border.all(
                      color: Colors.white.withValues(alpha: night ? .28 : .4)),
                ),
                child: Material(
                    type: MaterialType.transparency,
                    child: Padding(
                        padding: padding ?? EdgeInsets.zero, child: child)),
              ),
            )),
      ),
    );
  }
}

class _PanelBackground extends SingleChildRenderObjectWidget {
  const _PanelBackground(
      {required this.backdrop, required this.scroll, required super.child});
  final FrostedBackdrop? backdrop;
  final ScrollPosition? scroll;

  @override
  _RenderPanelBackground createRenderObject(BuildContext context) =>
      _RenderPanelBackground()..update(backdrop, scroll);

  @override
  void updateRenderObject(
      BuildContext context, _RenderPanelBackground renderObject) {
    renderObject.update(backdrop, scroll);
  }
}

class _RenderPanelBackground extends RenderProxyBox {
  FrostedBackdrop? _backdrop;
  ScrollPosition? _scroll;

  // A scrollable can translate a retained panel without asking it to paint.
  // Keep the sampled rectangle anchored to the window during that movement.
  void update(FrostedBackdrop? value, ScrollPosition? scroll) {
    if (_backdrop == value && _scroll == scroll) return;
    if (attached) _scroll?.removeListener(markNeedsPaint);
    _backdrop = value;
    _scroll = scroll;
    if (attached) _scroll?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scroll?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _scroll?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final scene = _backdrop;
    if (scene != null && scene.source.attached && !size.isEmpty) {
      final image = scene.image;
      final bounds = MatrixUtils.transformRect(
          getTransformTo(scene.source), Offset.zero & size);
      final scaleX = image.width / scene.source.size.width;
      final scaleY = image.height / scene.source.size.height;
      final source = Rect.fromLTRB(bounds.left * scaleX, bounds.top * scaleY,
          bounds.right * scaleX, bounds.bottom * scaleY);
      context.canvas.drawImageRect(image, source, offset & size,
          Paint()..filterQuality = FilterQuality.low);
    }
    super.paint(context, offset);
  }
}

class AppBackground extends StatefulWidget {
  final String? path;
  final WallpaperCrop? crop;
  final double opacity;
  final double cardTransparency;
  final double glassBlur;
  final bool cacheBlur;
  final Widget child;
  const AppBackground(
      {super.key,
      required this.path,
      this.crop,
      required this.opacity,
      this.cardTransparency = Settings.defaultCardTransparency,
      this.glassBlur = Settings.defaultGlassBlur,
      this.cacheBlur = false,
      required this.child});

  @override
  State<AppBackground> createState() => _AppBackgroundState();
}

class _AppBackgroundState extends State<AppBackground> {
  final _source = GlobalKey();
  FrostedBackdrop? _backdrop;
  Object? _signature;
  bool _pending = false;
  bool _failed = false;

  bool get _enabled =>
      widget.cacheBlur && widget.glassBlur > 0 && widget.cardTransparency > 0;

  // Capture only the wallpaper layer, never user content. At a large sigma
  // even a quarter-resolution copy retains the visible detail of the blur.
  void _captureAfterPaint() {
    if (!_enabled || _pending || _failed || _backdrop != null) return;
    _pending = true;
    final signature = _signature;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || signature != _signature) return;
      _pending = false;
      final source = _source.currentContext?.findRenderObject();
      if (source is! RenderRepaintBoundary ||
          !source.hasSize ||
          source.size.isEmpty) {
        return;
      }
      final scale = math.min(1536 / source.size.longestSide,
          (3 / widget.glassBlur).clamp(.25, 1.0));
      final sigma = widget.glassBlur * scale;
      ui.Image? snapshot;
      ui.Picture? picture;
      try {
        snapshot = source.toImageSync(pixelRatio: scale);
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawImage(
            snapshot,
            Offset.zero,
            Paint()
              ..imageFilter = ui.ImageFilter.blur(
                  sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp));
        picture = recorder.endRecording();
        final image = picture.toImageSync(snapshot.width, snapshot.height);
        setState(() => _backdrop = (image: image, source: source));
      } catch (error) {
        // Fall back to live blur if this renderer cannot snapshot.
        setState(() => _failed = true);
        debugPrint('Glass background cache unavailable: $error');
      } finally {
        picture?.dispose();
        snapshot?.dispose();
      }
    });
  }

  @override
  void dispose() {
    _backdrop?.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final night = theme.brightness == Brightness.dark;
    final path = widget.path;
    final signature = (
      MediaQuery.sizeOf(context),
      night,
      path,
      widget.crop,
      widget.opacity,
      widget.glassBlur,
      _enabled
    );
    if (signature != _signature) {
      _signature = signature;
      _pending = false;
      _failed = false;
      final oldImage = _backdrop?.image;
      _backdrop = null;
      if (oldImage != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => oldImage.dispose());
      }
    }
    if (path == null) _captureAfterPaint();
    return Stack(fit: StackFit.expand, children: [
      RepaintBoundary(
          key: _source,
          child: Stack(fit: StackFit.expand, children: [
            CustomPaint(painter: _GardenLandscape(night)),
            if (path != null)
              WallpaperFrame(
                  crop: widget.crop,
                  child: Image(
                      image: wallpaperImage(path),
                      key: ValueKey(path),
                      fit: BoxFit.cover,
                      alignment: legacyWallpaperAlignment,
                      opacity:
                          AlwaysStoppedAnimation(widget.opacity.clamp(0, 1)),
                      frameBuilder: (_, child, frame, synchronous) {
                        if (frame != null) _captureAfterPaint();
                        return child;
                      },
                      excludeFromSemantics: true,
                      errorBuilder: (_, error, stack) {
                        _captureAfterPaint();
                        return const SizedBox.shrink();
                      })),
            const DecoratedBox(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x80081323), Colors.transparent],
                        stops: [0, .22]))),
          ])),
      GlassEffects(
          transparency: widget.cardTransparency,
          blur: widget.glassBlur,
          backdrop: _backdrop,
          // Don't allocate a full-size live filter for just the first frame.
          liveBlur: !_enabled || _failed,
          hasWallpaper: path != null,
          child: BackdropGroup(
              child: path == null
                  ? widget.child
                  : Theme(
                      data: wallpaperTheme(theme, widget.cardTransparency),
                      child: widget.child))),
    ]);
  }
}

/// A resolution-independent layered landscape also serves as the fallback
/// while a user image loads or if it is no longer available.
class _GardenLandscape extends CustomPainter {
  final bool night;
  const _GardenLandscape(this.night);

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final sky = night
        ? const [Color(0xff152339), Color(0xff3e6073), Color(0xff60878b)]
        : const [Color(0xff508e9d), Color(0xffaecabe), Color(0xffffdfb2)];
    canvas.drawRect(
        bounds,
        Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topLeft,
                  end: const Alignment(.85, .46),
                  colors: sky)
              .createShader(bounds));
    canvas.drawRect(
        bounds,
        Paint()
          ..shader = RadialGradient(
              center: const Alignment(.46, -.31),
              radius: .59,
              colors: [
                night ? const Color(0x6893c3da) : const Color(0xcaffedcc),
                Colors.transparent
              ]).createShader(bounds));
    final mountains = night
        ? const [0xff3e5d73, 0xff25485c, 0xff1a3748, 0xff0c2538]
        : const [0xff87a6a3, 0xff618e8e, 0xff38686d, 0xff1e4b54];
    for (var layer = 0; layer < mountains.length; layer++) {
      final path = Path()..moveTo(0, size.height);
      final random = math.Random(layer);
      for (double x = 0; x <= size.width + 2; x += 2) {
        final t = x / math.max(1, size.width);
        final y = size.height *
                (.45 +
                    layer * .135 +
                    .092 * math.sin(t * 5 + layer * 1.8) +
                    .029 * math.cos(t * 17 + layer)) -
            random.nextDouble() * (layer + 1) * 2;
        path.lineTo(x, y);
      }
      path.lineTo(size.width, size.height);
      path.close();
      canvas.drawPath(path, Paint()..color = Color(mountains[layer]));
    }
  }

  @override
  bool shouldRepaint(_GardenLandscape oldDelegate) =>
      night != oldDelegate.night;
}
