import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_background.dart';
import 'domain/models.dart';
import 'garden_theme.dart';

/// Displays the same panel and background used by the main window, using only
/// the values being edited. The settings dialog owns save and cancellation.
class GlassSettings extends StatelessWidget {
  const GlassSettings({
    super.key,
    required this.theme,
    required this.background,
    this.crop,
    required this.imageOpacity,
    required this.transparency,
    required this.blur,
    required this.onChanged,
  });

  final String theme;
  final String? background;
  final WallpaperCrop? crop;
  final double imageOpacity, transparency, blur;
  final void Function(double transparency, double blur) onChanged;

  @override
  Widget build(BuildContext context) {
    final dark = switch (theme) {
      'dark' => true,
      'light' => false,
      _ => MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    final previewTheme = dark ? GardenTheme.dark : GardenTheme.light;
    final percent = (transparency * 100).round();
    final frost = blur == 0 ? '关闭' : '${blur.round()} px';
    final text = Theme.of(context).textTheme;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('玻璃效果', style: text.titleMedium),
          TextButton(
            key: const ValueKey('reset-glass'),
            onPressed: () => onChanged(
                Settings.defaultCardTransparency, Settings.defaultGlassBlur),
            child: const Text('恢复默认'),
          ),
        ],
      ),
      ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          height: math.max(114, MediaQuery.textScalerOf(context).scale(16) * 5),
          child: Theme(
            data: previewTheme,
            child: AppBackground(
              path: background,
              crop: crop,
              opacity: imageOpacity,
              cardTransparency: transparency,
              glassBlur: blur,
              child: Center(
                child: FractionallySizedBox(
                  widthFactor: .76,
                  heightFactor: .72,
                  child: GlassPanel(
                    radius: 18,
                    key: const ValueKey('background-card-preview'),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.spa_outlined,
                                size: 20,
                                color: previewTheme.colorScheme.primary),
                            const SizedBox(width: 6),
                            Text('专注花园',
                                style: previewTheme.textTheme.titleMedium),
                          ]),
                        ),
                        const SizedBox(height: 3),
                        Text('玻璃效果预览',
                            style: previewTheme.textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text('磨砂强度 $frost'),
      Slider(
        key: const ValueKey('glass-blur'),
        value: blur,
        max: Settings.maxGlassBlur,
        divisions: Settings.maxGlassBlur.toInt(),
        label: frost,
        semanticFormatterCallback: (v) =>
            v == 0 ? '关闭磨砂' : '磨砂强度 ${v.round()} 像素',
        onChanged: (v) => onChanged(transparency, v),
      ),
      Text('卡片透明度 $percent%'),
      Slider(
        key: const ValueKey('card-transparency'),
        value: transparency,
        divisions: 100,
        label: '$percent%',
        semanticFormatterCallback: (v) => '卡片透明度 ${(100 * v).round()}%',
        onChanged: (v) => onChanged(v, blur),
      ),
      Text(
          transparency == 0
              ? '卡片已完全不透明。提高透明度后即可看到磨砂效果。'
              : '磨砂越强，背景越模糊。透明度越高，背景越清晰可见。白字下方保留一层暗色衬底。',
          style: text.bodySmall),
    ]);
  }
}
