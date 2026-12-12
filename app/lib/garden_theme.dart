import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Both appearances use light text on smoked glass. The OS appearance controls
/// the wallpaper, tint and contrast, not the polarity of the text.
abstract final class GardenTheme {
  static final light = _build(Brightness.light);
  static final dark = _build(Brightness.dark);

  static const mint = Color(0xffa3ffe4);
  static const ink = Color(0xff103b35);
  static const gold = Color(0xffffdb86);
  static const secondaryText = Color(0xefffffff);
  static const _border = BorderSide(color: Color(0x45ffffff));
  static const _shadow = [
    Shadow(color: Color(0x49131626), blurRadius: 4, offset: Offset(0, 1))
  ];

  static ThemeData _build(Brightness brightness) {
    final night = brightness == Brightness.dark;
    final tint = night ? const Color(0xff081222) : const Color(0xff242630);
    final solid = night ? const Color(0xff1b2634) : const Color(0xff343943);
    final colors = ColorScheme.fromSeed(
      seedColor: mint,
      brightness: Brightness.dark,
    ).copyWith(
      brightness: brightness,
      primary: night ? const Color(0xff8cedd5) : mint,
      onPrimary: ink,
      primaryContainer: const Color(0xff2d615a),
      onPrimaryContainer: Colors.white,
      secondary: mint,
      onSecondary: ink,
      secondaryContainer: const Color(0xff386962),
      onSecondaryContainer: Colors.white,
      tertiary: gold,
      onTertiary: const Color(0xff462f06),
      surface: solid,
      surfaceContainerLow: tint,
      surfaceContainer: solid,
      surfaceContainerHigh: const Color(0xff394653),
      surfaceContainerHighest: const Color(0xff526070),
      onSurface: Colors.white,
      onSurfaceVariant: secondaryText,
      outline: const Color(0x99ffffff),
      outlineVariant: const Color(0x38ffffff),
      error: const Color(0xffffb6a8),
      surfaceTint: Colors.transparent,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      fontFamilyFallback: const [
        'Microsoft YaHei UI',
        'Microsoft YaHei',
        'Noto Sans CJK SC'
      ],
      splashFactory: NoSplash.splashFactory,
      scaffoldBackgroundColor: solid,
      iconTheme: const IconThemeData(color: secondaryText),
      dividerColor: const Color(0x30ffffff),
    );
    final type = base.textTheme.apply(
      bodyColor: Colors.white,
      displayColor: Colors.white,
    );
    TextStyle heading(TextStyle? from, double size) => from!.copyWith(
          fontSize: size,
          fontWeight: FontWeight.w700,
          height: 1.32,
          letterSpacing: .1,
          shadows: _shadow,
        );
    final text = type.copyWith(
      headlineSmall: heading(type.headlineSmall, 23),
      titleLarge: heading(type.titleLarge, 21),
      titleMedium: heading(type.titleMedium, 17),
      titleSmall: heading(type.titleSmall, 15),
      bodyMedium: type.bodyMedium!.copyWith(height: 1.45, shadows: _shadow),
      bodySmall: type.bodySmall!.copyWith(
          color: secondaryText, fontSize: 13, height: 1.4, shadows: _shadow),
    );
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(24)),
      side: _border,
    );
    final capsule = ButtonStyle(
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      textStyle: WidgetStatePropertyAll(
          text.labelLarge!.copyWith(fontWeight: FontWeight.w700, fontSize: 14)),
      padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
      minimumSize: const WidgetStatePropertyAll(Size(48, 40)),
      elevation: const WidgetStatePropertyAll(0),
    );
    const field = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(15)),
      borderSide: _border,
    );
    return base.copyWith(
      textTheme: text,
      appBarTheme: AppBarThemeData(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        titleTextStyle: text.titleLarge,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      cardTheme: CardThemeData(
          color: tint.withValues(alpha: .48),
          margin: EdgeInsets.zero,
          shape: shape,
          elevation: 0,
          surfaceTintColor: Colors.transparent),
      dialogTheme: DialogThemeData(
          backgroundColor: solid.withValues(alpha: .97),
          shape: shape,
          surfaceTintColor: Colors.transparent,
          titleTextStyle: text.titleLarge,
          contentTextStyle: text.bodyMedium),
      bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: solid, surfaceTintColor: Colors.transparent),
      popupMenuTheme: PopupMenuThemeData(
          color: solid,
          surfaceTintColor: Colors.transparent,
          shape: shape.copyWith(borderRadius: BorderRadius.circular(17))),
      inputDecorationTheme: InputDecorationThemeData(
        isDense: true,
        filled: true,
        fillColor: const Color(0x38131b28),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        border: field,
        enabledBorder: field,
        focusedBorder: field.copyWith(
            borderSide: BorderSide(color: colors.primary, width: 1.6)),
        labelStyle: const TextStyle(color: secondaryText),
        hintStyle: const TextStyle(color: Colors.white70),
        prefixIconColor: secondaryText,
        suffixIconColor: secondaryText,
      ),
      filledButtonTheme: FilledButtonThemeData(
          style: capsule.copyWith(
        elevation: const WidgetStatePropertyAll(3),
        shadowColor: const WidgetStatePropertyAll(Colors.black54),
        side: const WidgetStatePropertyAll(BorderSide(color: Colors.white38)),
      )),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: capsule.copyWith(
        side: const WidgetStatePropertyAll(_border),
        backgroundColor: const WidgetStatePropertyAll(Color(0x60131622)),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? Colors.white38
                : Colors.white),
      )),
      navigationRailTheme: NavigationRailThemeData(
          backgroundColor: Colors.transparent,
          indicatorColor: mint,
          selectedIconTheme: const IconThemeData(color: ink),
          unselectedIconTheme: const IconThemeData(color: secondaryText),
          selectedLabelTextStyle: text.labelMedium!
              .copyWith(color: mint, fontWeight: FontWeight.w700),
          unselectedLabelTextStyle:
              text.labelMedium!.copyWith(color: secondaryText)),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        height: 66,
        indicatorColor: mint,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 12,
            color:
                states.contains(WidgetState.selected) ? mint : Colors.white)),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected) ? ink : Colors.white)),
      ),
      dividerTheme:
          const DividerThemeData(color: Color(0x33ffffff), thickness: 1),
      listTileTheme: ListTileThemeData(
          iconColor: secondaryText,
          titleTextStyle: text.titleMedium!.copyWith(fontSize: 16),
          subtitleTextStyle: text.bodySmall,
          minVerticalPadding: 6),
      chipTheme: ChipThemeData(
          shape: const StadiumBorder(),
          side: _border,
          backgroundColor: const Color(0x44131622),
          selectedColor: colors.secondaryContainer,
          labelStyle: text.labelLarge!.copyWith(color: Colors.white),
          checkmarkColor: Colors.white),
    );
  }
}
