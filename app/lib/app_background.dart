import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'domain/models.dart';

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
  const GlassEffects({
    super.key,
    required this.transparency,
    required this.blur,
    required this.hasWallpaper,
    required super.child,
  });

  @override
  bool updateShouldNotify(GlassEffects oldWidget) =>
      transparency != oldWidget.transparency ||
      blur != oldWidget.blur ||
      hasWallpaper != oldWidget.hasWallpaper;
}

ThemeData wallpaperTheme(ThemeData base, double transparency) => base.copyWith(
      cardTheme: base.cardTheme.copyWith(
        color: base.colorScheme.surfaceContainerLow
            .withValues(alpha: 1 - transparency.clamp(0, 1)),
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
      ),
    );

/// One blur per panel, shared between non-overlapping siblings. Rows and
/// controls inside a panel use the existing glass instead of filtering again.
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
        child: BackdropFilter.grouped(
          filter: ui.ImageFilter.blur(
              sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp),
          enabled: blur > 0 && transparency > 0,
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
                child:
                    Padding(padding: padding ?? EdgeInsets.zero, child: child)),
          ),
        ),
      ),
    );
  }
}

class AppBackground extends StatelessWidget {
  final String? path;
  final double opacity;
  final double cardTransparency;
  final double glassBlur;
  final Widget child;
  const AppBackground(
      {super.key,
      required this.path,
      required this.opacity,
      this.cardTransparency = Settings.defaultCardTransparency,
      this.glassBlur = Settings.defaultGlassBlur,
      required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final night = theme.brightness == Brightness.dark;
    return Stack(fit: StackFit.expand, children: [
      RepaintBoundary(
          child: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _GardenLandscape(night)),
        if (path != null)
          Image.file(File(path!),
              key: ValueKey(path),
              fit: BoxFit.cover,
              alignment: const Alignment(.12, .72),
              opacity: AlwaysStoppedAnimation(opacity.clamp(0, 1)),
              cacheWidth: 1920,
              excludeFromSemantics: true,
              errorBuilder: (_, error, stack) => const SizedBox.shrink()),
        const DecoratedBox(
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x80081323), Colors.transparent],
                    stops: [0, .22]))),
      ])),
      GlassEffects(
          transparency: cardTransparency,
          blur: glassBlur,
          hasWallpaper: path != null,
          child: BackdropGroup(
              child: path == null
                  ? child
                  : Theme(
                      data: wallpaperTheme(theme, cardTransparency),
                      child: child))),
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
