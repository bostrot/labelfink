import 'package:material_ui/material_ui.dart';

import 'colors.dart';

/// Builds the light and the dark theme.
ThemeData finkTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors = dark ? FinkColors.dark : FinkColors.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: colors.teal,
    onPrimary: dark ? colors.liner : Colors.white,
    secondary: colors.wing,
    onSecondary: colors.onWing,
    error: colors.face,
    onError: dark ? colors.liner : Colors.white,
    surface: colors.liner,
    onSurface: colors.ink,
    onSurfaceVariant: colors.inkSoft,
    outline: colors.inkSoft,
    outlineVariant: colors.line,
    surfaceContainerLowest: colors.liner,
    surfaceContainerLow: colors.sheet,
    surfaceContainer: colors.sheet,
    surfaceContainerHigh: colors.sheet,
    surfaceContainerHighest: colors.line,
  );
  TextStyle style(double size, FontWeight weight, double height) => TextStyle(
    fontFamily: 'Rubik',
    fontSize: size,
    fontWeight: weight,
    height: height,
    color: colors.ink,
  );
  final text = TextTheme(
    displaySmall: style(34, FontWeight.w800, 1.1).copyWith(letterSpacing: -0.8),
    headlineMedium: style(
      27,
      FontWeight.w800,
      1.15,
    ).copyWith(letterSpacing: -0.5),
    titleLarge: style(20, FontWeight.w700, 1.25).copyWith(letterSpacing: -0.2),
    titleMedium: style(16, FontWeight.w600, 1.3),
    titleSmall: style(14, FontWeight.w600, 1.3),
    bodyLarge: style(16, FontWeight.w400, 1.45),
    bodyMedium: style(15, FontWeight.w400, 1.45),
    bodySmall: style(13, FontWeight.w400, 1.4).copyWith(color: colors.inkSoft),
    labelLarge: style(16, FontWeight.w700, 1.2),
    labelMedium: style(13, FontWeight.w600, 1.2),
    labelSmall: style(12, FontWeight.w600, 1.2),
  );
  final keyShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(Corner.key),
  );
  OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(Corner.key),
    borderSide: BorderSide(color: color, width: width),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'Rubik',
    textTheme: text,
    extensions: [colors],
    scaffoldBackgroundColor: colors.liner,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.liner,
      surfaceTintColor: Colors.transparent,
      foregroundColor: colors.ink,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.sheet,
      surfaceTintColor: Colors.transparent,
      indicatorColor: colors.ink,
      indicatorShape: keyShape,
      height: 72,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? colors.sheet
              : colors.inkSoft,
        ),
      ),
      labelTextStyle: WidgetStatePropertyAll(text.labelSmall),
    ),
    dividerTheme: DividerThemeData(color: colors.line, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.sheet,
      hintStyle: text.bodyLarge!.copyWith(color: colors.inkSoft),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border(colors.line, 1.5),
      enabledBorder: border(colors.line, 1.5),
      focusedBorder: border(colors.teal, 2.5),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: colors.ink,
      inactiveTrackColor: colors.line,
      thumbColor: colors.ink,
      overlayColor: colors.ink.withValues(alpha: 0.1),
      trackHeight: 6,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? colors.onWing
            : colors.inkSoft,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? colors.wing : colors.liner,
      ),
      trackOutlineColor: WidgetStatePropertyAll(colors.inkSoft),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.liner,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: colors.line,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.ink,
      contentTextStyle: text.bodyMedium!.copyWith(color: colors.liner),
      behavior: SnackBarBehavior.floating,
      shape: keyShape,
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: colors.teal,
        textStyle: text.labelLarge!.copyWith(fontSize: 15),
        minimumSize: const Size(48, 48),
        shape: keyShape,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: colors.ink,
        minimumSize: const Size(48, 48),
        shape: keyShape,
      ),
    ),
  );
}
