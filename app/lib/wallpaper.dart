import 'dart:io';

import 'package:flutter/widgets.dart';
import 'domain/models.dart';

// Use one cache key for full-size windows, settings previews and eviction.
// Bound both axes and never enlarge a small or very tall source on decode.
ResizeImage wallpaperImage(String path) => ResizeImage(FileImage(File(path)),
    width: 1920, height: 1920, policy: ResizeImagePolicy.fit);

const legacyWallpaperAlignment = Alignment(.12, .72);

/// Clip in source coordinates before filling a differently sized window.
/// The image keeps its intrinsic size until FittedBox scales the selection.
class WallpaperFrame extends StatelessWidget {
  const WallpaperFrame({super.key, required this.crop, required this.child});
  final WallpaperCrop? crop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rect = crop;
    if (rect == null) return child;
    final width = rect.right - rect.left, height = rect.bottom - rect.top;
    double offset(double start, double extent) =>
        extent >= 1 ? 0 : (2 * start / (1 - extent) - 1).clamp(-1.0, 1.0);
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: ClipRect(
        child: Align(
          alignment:
              Alignment(offset(rect.left, width), offset(rect.top, height)),
          widthFactor: width,
          heightFactor: height,
          child: child,
        ),
      ),
    );
  }
}
