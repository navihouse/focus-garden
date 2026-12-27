import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';

/// Keeps the regular rail for touch scrolling, keyboard and accessibility.
/// Mouse selection is committed at the release point, independently of the lens.
class GlassRail extends StatefulWidget {
  final int selectedIndex;
  final List<String> titles;
  final Widget Function(int index) iconBuilder;
  final ValueChanged<int> onDestinationSelected;

  const GlassRail({
    super.key,
    required this.selectedIndex,
    required this.titles,
    required this.iconBuilder,
    required this.onDestinationSelected,
  });

  @override
  State<GlassRail> createState() => _GlassRailState();
}

class _GlassRailState extends State<GlassRail>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _labels = <int, GlobalKey>{};
  final _point = ValueNotifier(Offset.zero);
  late final _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 75),
      reverseDuration: const Duration(milliseconds: 150));
  late final Ticker _motion = createTicker(_tick);
  int? _mouse;
  Offset _target = Offset.zero;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    _fade.dispose();
    _point.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  bool _key(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final escape =
        event.logicalKey == LogicalKeyboardKey.escape && _mouse != null;
    if (escape || _mouse == null) _cancel();
    return escape;
  }

  void _cancel() {
    _mouse = null;
    _hide();
  }

  void _hide() {
    _motion.stop();
    if (!_fade.isDismissed && _fade.status != AnimationStatus.reverse) {
      _fade.reverse();
    }
  }

  // Use the laid-out tap targets, including their scroll offset and text scale.
  // A clipped destination must never receive a release in the rail's padding.
  int? _destination(Offset local, RenderBox rail) {
    if (!(Offset.zero & rail.size).contains(local)) return null;
    for (var i = 0; i < widget.titles.length; i++) {
      RenderBox? target;
      _labels[i]?.currentContext?.visitAncestorElements((element) {
        if (element.widget is InkResponse) {
          target = element.renderObject as RenderBox?;
          return false;
        }
        return element.widget is! NavigationRail;
      });
      final box = target;
      if (box == null || !box.hasSize) continue;
      Rect bounds(RenderBox b) =>
          b.localToGlobal(Offset.zero, ancestor: rail) & b.size;
      if (!bounds(box).contains(local)) continue;
      final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport is RenderBox && !bounds(viewport).contains(local)) {
        return null;
      }
      return i;
    }
    return null;
  }

  // Follow continuous coordinates with the same 18 ms time constant as the
  // preview. Only the glass layer repaints while the pointer moves.
  void _tick(Duration elapsed) {
    final micros = (elapsed - _lastTick).inMicroseconds;
    _lastTick = elapsed;
    final delta = _target - _point.value;
    if (delta.distance < .1) {
      _point.value = _target;
      _motion.stop();
    } else {
      _point.value += delta * (1 - math.exp(-micros / 18000));
    }
  }

  int? _track(PointerEvent event) {
    final rail = context.findRenderObject()! as RenderBox;
    final local = rail.globalToLocal(event.position);
    final index = _destination(local, rail);
    if (index == null) {
      _hide();
      return null;
    }
    _target = local;
    final instant = MediaQuery.disableAnimationsOf(context);
    if (instant ||
        _fade.isDismissed ||
        _fade.status == AnimationStatus.reverse) {
      _motion.stop();
      _point.value = local;
    } else if (!_motion.isActive && _point.value != local) {
      _lastTick = const Duration(milliseconds: -8);
      _motion.start();
    }
    if (instant) {
      _fade.value = 1;
    } else if (!_fade.isCompleted && _fade.status != AnimationStatus.forward) {
      _fade.forward();
    }
    return index;
  }

  void _hover(PointerEvent event) {
    if (_mouse == null &&
        event.kind == PointerDeviceKind.mouse &&
        event.buttons == 0) {
      _track(event);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: _hover,
      onHover: _hover,
      onExit: (_) => _hide(),
      child: Listener(
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse &&
              event.buttons == kPrimaryMouseButton) {
            _mouse = event.pointer;
            _track(event);
          }
        },
        onPointerMove: (event) {
          if (event.pointer == _mouse) _track(event);
        },
        onPointerUp: (event) {
          if (event.pointer != _mouse) return;
          _mouse = null;
          final index = _track(event);
          if (index != null) widget.onDestinationSelected(index);
        },
        onPointerCancel: (event) {
          if (event.pointer == _mouse) _cancel();
        },
        child: RawGestureDetector(
          // Suppress the original mouse-down tile's tap even on short drags
          // and Escape. Other devices keep the framework's gesture handling.
          gestures: {
            EagerGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              () => EagerGestureRecognizer(
                supportedDevices: const {PointerDeviceKind.mouse},
                allowedButtonsFilter: (buttons) =>
                    buttons == kPrimaryMouseButton,
              ),
              (_) {},
            ),
          },
          child: Stack(fit: StackFit.passthrough, children: [
            Positioned.fill(
                child: IgnorePointer(child: RepaintBoundary(child: _lens()))),
            NavigationRail(
              scrollable: true,
              selectedIndex: widget.selectedIndex,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: widget.onDestinationSelected,
              destinations: List.generate(
                  widget.titles.length,
                  (i) => NavigationRailDestination(
                        icon: widget.iconBuilder(i),
                        label: Text(widget.titles[i],
                            key: _labels.putIfAbsent(i, GlobalKey.new)),
                      )),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _lens() => LayoutBuilder(builder: (context, bounds) {
        const inset = 5.0;
        final width = bounds.maxWidth - 2 * inset;
        final height = math.min(bounds.maxHeight - 2 * inset, 62.0);
        if (height <= 0 || width <= 0) return const SizedBox.shrink();
        return AnimatedBuilder(
          animation: Listenable.merge([_fade, _point]),
          builder: (_, child) {
            if (_fade.isDismissed) return const SizedBox.shrink();
            final cursor = _point.value;
            final top = (cursor.dy - height / 2)
                .clamp(inset, bounds.maxHeight - height - inset);
            final spark =
                (cursor.dx / bounds.maxWidth * 2 - 1).clamp(-.84, .84);
            // Translate the existing layer instead of repositioning the
            // Stack child (layout) and applying a permanent opacity layer.
            return Stack(clipBehavior: Clip.none, children: [
              Positioned(
                top: 0,
                left: inset,
                width: width,
                height: height,
                child: Transform.translate(
                  offset: Offset(0, top),
                  child: FadeTransition(
                    opacity: _fade,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('garden-rail-lens'),
                        painter: _GlassHighlight(spark),
                      ),
                    ),
                  ),
                ),
              ),
            ]);
          },
        );
      });
}

/// The rail already blurs the background. Keep the moving reflections behind
/// the icons and text so the extra highlight never blurs their edges.
class _GlassHighlight extends CustomPainter {
  final double spark;
  const _GlassHighlight(this.spark);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape =
        RRect.fromRectAndRadius(rect.deflate(.75), const Radius.circular(19));
    final paint = Paint()
      ..color = const Color(0x477effee)
      ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 7);
    canvas.drawRRect(shape, paint);
    paint
      ..maskFilter = null
      ..color = Colors.white;
    void layer(Gradient gradient) {
      paint.shader = gradient.createShader(rect);
      canvas.drawRRect(shape, paint);
    }

    layer(const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0x63dbffff),
        Color(0x347edccd),
        Color(0x226dd8c8),
        Color(0x58a5fff7)
      ],
      stops: [0, .42, .64, 1],
    ));
    layer(RadialGradient(
      center: Alignment(spark, -1.12),
      radius: .79,
      colors: const [Color(0x9cffffff), Color(0x22d9ffff), Color(0x00d9ffff)],
      stops: const [0, .6, 1],
    ));
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    layer(const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Colors.white,
        Color(0x97c7ffff),
        Color(0x66aeffe6),
        Color(0xffbdfff2)
      ],
      stops: [0, .25, .51, 1],
    ));
  }

  @override
  bool shouldRepaint(_GlassHighlight oldDelegate) => spark != oldDelegate.spark;
}
