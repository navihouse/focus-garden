import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'app_controller.dart';

class PinnedFocusView extends StatefulWidget {
  final AppController c;
  final Widget dial;
  final Widget controls;

  const PinnedFocusView(this.c,
      {super.key, required this.dial, required this.controls});

  @override
  State<PinnedFocusView> createState() => _PinnedFocusViewState();
}

class _PinnedFocusViewState extends State<PinnedFocusView> {
  // The desktop compositor supplies the blur and opacity. Keep the controls
  // neutral and at full contrast even over a bright desktop.
  static const _capsule = ButtonStyle(
    shape: WidgetStatePropertyAll(StadiumBorder()),
    minimumSize: WidgetStatePropertyAll(Size(118, 44)),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 21)),
    textStyle: WidgetStatePropertyAll(
        TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
    elevation: WidgetStatePropertyAll(2),
    shadowColor: WidgetStatePropertyAll(Colors.black38),
    surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
  );

  static final _glassTheme = ThemeData(
    splashFactory: NoSplash.splashFactory,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.grey,
      brightness: Brightness.dark,
      dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
    ).copyWith(
      primary: Colors.white,
      onPrimary: const Color(0xff162724),
      onSurface: Colors.white,
      onSurfaceVariant: const Color(0xeeffffff),
      outline: Colors.white70,
      surfaceContainerHighest: const Color(0x41ffffff),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: _capsule.copyWith(
        backgroundColor: const WidgetStatePropertyAll(Color(0xffecfff9)),
        side: const WidgetStatePropertyAll(BorderSide(color: Colors.white70)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: _capsule.copyWith(
        foregroundColor: const WidgetStatePropertyAll(Colors.white),
        backgroundColor: const WidgetStatePropertyAll(Color(0x80131622)),
        side: const WidgetStatePropertyAll(BorderSide(color: Colors.white24)),
      ),
    ),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStatePropertyAll(Colors.white),
        backgroundColor: WidgetStatePropertyAll(Color(0x80131622)),
      ),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: Color(0xf5252731),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
        side: BorderSide(color: Colors.white24),
      ),
      surfaceTintColor: Colors.transparent,
    ),
  );

  bool overMenuCorner = false;

  void unpin() => widget.c.perform(() => widget.c.setFocusPinned(false));

  void showOptions(BuildContext context, Offset position) {
    final c = widget.c;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final anchor = overlay.globalToLocal(position);
    final percent = (c.settings.pinnedTransparency * 100).round();
    final levels = {0, 20, 40, 60, 70, percent}.toList()..sort();
    showMenu<void>(
        context: context,
        position: RelativeRect.fromRect(
            Rect.fromLTWH(anchor.dx, anchor.dy, 0, 0),
            Offset.zero & overlay.size),
        items: [
          PopupMenuItem(onTap: unpin, child: const Text('取消置顶')),
          const PopupMenuDivider(),
          for (final level in levels)
            CheckedPopupMenuItem(
                height: 36,
                checked: level == percent,
                onTap: () =>
                    c.perform(() => c.setPinnedTransparency(level / 100)),
                child: Text('透明度 $level%')),
        ]);
  }

  @override
  Widget build(BuildContext context) =>
      Theme(data: _glassTheme, child: Builder(builder: _buildGlass));

  Widget _buildGlass(BuildContext context) {
    return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): unpin},
        child: Focus(
            autofocus: true,
            child: Material(
                key: const ValueKey('pinned-glass-surface'),
                type: MaterialType.transparency,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: widget.c.pinnedGlassAvailable
                            ? null
                            : const Color(0xff272727),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0x65ffffff))),
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onSecondaryTapUp: (e) =>
                            showOptions(context, e.globalPosition),
                        child: Stack(children: [
                          Positioned.fill(
                              child: GestureDetector(
                                  key: const ValueKey('pinned-drag-area'),
                                  behavior: HitTestBehavior.opaque,
                                  excludeFromSemantics: true,
                                  onPanStart: (_) => widget.c.perform(() async {
                                        await AppController.native
                                            .invokeMethod<void>(
                                                'startPinnedWindowDrag');
                                      }))),
                          Positioned.fill(
                              child: FittedBox(
                                  fit: BoxFit.contain,
                                  child: SizedBox(
                                      width: 402,
                                      height: 358,
                                      child: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    IgnorePointer(
                                                        child: widget.dial),
                                                    const SizedBox(height: 16),
                                                    widget.controls
                                                  ])))))),
                          Positioned(
                              top: 4,
                              right: 4,
                              child: MouseRegion(
                                  onEnter: (_) =>
                                      setState(() => overMenuCorner = true),
                                  onExit: (_) =>
                                      setState(() => overMenuCorner = false),
                                  child: SizedBox.square(
                                      dimension: 40,
                                      child: overMenuCorner
                                          ? Builder(
                                              builder: (corner) => IconButton(
                                                  tooltip: '置顶窗口选项',
                                                  icon: const Icon(
                                                      Icons.more_horiz),
                                                  onPressed: () {
                                                    final box = corner
                                                            .findRenderObject()!
                                                        as RenderBox;
                                                    showOptions(
                                                        context,
                                                        box.localToGlobal(
                                                            Offset(
                                                                0,
                                                                box.size
                                                                    .height)));
                                                  }))
                                          : null))),
                          for (final (edge, x, y, cursor) in _resizeHandles)
                            Positioned(
                              left: x <= 0 ? 0 : null,
                              right: x >= 0 ? 0 : null,
                              top: y <= 0 ? 0 : null,
                              bottom: y >= 0 ? 0 : null,
                              width: x == 0 ? null : (y == 0 ? 7 : 14),
                              height: y == 0 ? null : (x == 0 ? 7 : 14),
                              child: MouseRegion(
                                cursor: cursor,
                                child: Listener(
                                  behavior: HitTestBehavior.opaque,
                                  onPointerDown: (event) {
                                    if (event.kind == PointerDeviceKind.mouse &&
                                        event.buttons == kPrimaryMouseButton) {
                                      windowManager.startResizing(edge);
                                    }
                                  },
                                ),
                              ),
                            ),
                        ]))))));
  }
}

// Edges precede corners so diagonal handles win in their overlapping area.
const _resizeHandles = [
  (ResizeEdge.left, -1, 0, SystemMouseCursors.resizeLeftRight),
  (ResizeEdge.right, 1, 0, SystemMouseCursors.resizeLeftRight),
  (ResizeEdge.top, 0, -1, SystemMouseCursors.resizeUpDown),
  (ResizeEdge.bottom, 0, 1, SystemMouseCursors.resizeUpDown),
  (ResizeEdge.topLeft, -1, -1, SystemMouseCursors.resizeUpLeftDownRight),
  (ResizeEdge.topRight, 1, -1, SystemMouseCursors.resizeUpRightDownLeft),
  (ResizeEdge.bottomLeft, -1, 1, SystemMouseCursors.resizeUpRightDownLeft),
  (ResizeEdge.bottomRight, 1, 1, SystemMouseCursors.resizeUpLeftDownRight),
];
