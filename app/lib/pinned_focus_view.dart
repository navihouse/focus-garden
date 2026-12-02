import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  bool overMenuCorner = false;

  void unpin() => widget.c.perform(() => widget.c.setFocusPinned(false));

  void showOptions(Offset position) {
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
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): unpin},
        child: Focus(
            autofocus: true,
            child: Material(
                color: colors.surface,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              colors.surfaceContainerLow,
                              colors.surface
                            ]),
                        border: Border.all(
                            width: 1,
                            color: colors.onSurface.withValues(alpha: .12))),
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onSecondaryTapUp: (e) => showOptions(e.globalPosition),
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
                          Center(
                              child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IgnorePointer(child: widget.dial),
                                            const SizedBox(height: 20),
                                            widget.controls
                                          ])))),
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
                                                    showOptions(box
                                                        .localToGlobal(Offset(0,
                                                            box.size.height)));
                                                  }))
                                          : null))),
                        ]))))));
  }
}
