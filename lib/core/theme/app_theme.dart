import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'neumorphic_theme.dart';
import '../ui/kit/page_motion.dart';

class AppTheme {
  AppTheme._();

  static TextStyle _akira({
    required double size,
    FontWeight weight = FontWeight.w800,
    double letterSpacing = 0.05,
    double height = 1.1,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: NeuTheme.fontFamilyDisplay,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: height,
      color: color,
    );
  }

  static TextStyle _inter({
    required double size,
    FontWeight weight = FontWeight.w400,
    double letterSpacing = 0.0,
    double height = 1.5,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: NeuTheme.fontFamilyBody,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: height,
      color: color,
    );
  }

  static ThemeData darkTheme(Color accentColor) {
    final bg = NeuTheme.darkBackground;
    final surface = NeuTheme.darkSurface;
    const onSurface = NeuTheme.darkOnSurface;
    const onSurfaceVar = NeuTheme.darkOnSurfaceVariant;

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.dark(
        surface: surface,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVar,
        primary: NeuTheme.tuneAccent(accentColor, Brightness.dark),
        onPrimary: NeuTheme.onAccent(
            NeuTheme.tuneAccent(accentColor, Brightness.dark)),
        secondary: NeuTheme.accentAlt,
        onSecondary: const Color(0xFF2A1A3E),
        tertiary: NeuTheme.accentWarm,
        error: NeuTheme.error,
        onError: Colors.white,
      ),
      textTheme: TextTheme(
        displayLarge: _akira(size: 40, color: onSurface),
        displayMedium: _akira(size: 32, color: onSurface),
        displaySmall: _akira(size: 24, color: onSurface),
        headlineLarge: _akira(size: 22, weight: FontWeight.w700, color: onSurface),
        headlineMedium: _akira(size: 18, weight: FontWeight.w700, color: onSurface),
        headlineSmall: _akira(size: 15, weight: FontWeight.w700, color: onSurface),
        titleLarge: _inter(size: 20, weight: FontWeight.w600, color: onSurface),
        titleMedium: _inter(size: 16, weight: FontWeight.w600, color: onSurface),
        titleSmall: _inter(size: 14, weight: FontWeight.w600, color: onSurface),
        bodyLarge: _inter(size: 16, color: onSurface),
        bodyMedium: _inter(size: 14, color: onSurfaceVar),
        bodySmall: _inter(size: 12, color: onSurfaceVar),
        labelLarge: _inter(size: 14, weight: FontWeight.w600, color: onSurface),
        labelMedium: _inter(size: 12, weight: FontWeight.w500, color: onSurfaceVar),
        labelSmall: _inter(size: 11, weight: FontWeight.w500, letterSpacing: 0.5, color: onSurfaceVar),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        titleTextStyle: _akira(size: 18, weight: FontWeight.w700, color: onSurface),
        iconTheme: const IconThemeData(color: onSurface),
      ),
      iconTheme: const IconThemeData(color: onSurface, size: 24),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: SoftLiftTransitionsBuilder(),
        TargetPlatform.iOS: SoftLiftTransitionsBuilder(),
      }),
      dividerTheme: DividerThemeData(
        color: Colors.white.withAlpha((0.06 * 255).round()),
        thickness: 1,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: accentColor,
        unselectedItemColor: onSurfaceVar,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        indicatorColor: accentColor.withAlpha((0.15 * 255).round()),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return _inter(size: 11, weight: FontWeight.w600, color: accentColor);
          }
          return _inter(size: 11, weight: FontWeight.w500, color: onSurfaceVar);
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: accentColor, size: 24);
          }
          return const IconThemeData(color: onSurfaceVar, size: 24);
        }),
      ),
    );
  }

  static ThemeData lightTheme(Color accentColor) {
    final bg = NeuTheme.lightBackground;
    final surface = NeuTheme.lightSurface;
    const onSurface = NeuTheme.lightOnSurface;
    const onSurfaceVar = NeuTheme.lightOnSurfaceVariant;

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.light(
        surface: surface,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVar,
        primary: NeuTheme.tuneAccent(accentColor, Brightness.light),
        onPrimary: NeuTheme.onAccent(
            NeuTheme.tuneAccent(accentColor, Brightness.light)),
        secondary: const Color(0xFF7B2FBE),
        onSecondary: Colors.white,
        tertiary: const Color(0xFFD97721),
        error: NeuTheme.error,
        onError: Colors.white,
      ),
      textTheme: TextTheme(
        displayLarge: _akira(size: 40, color: onSurface),
        displayMedium: _akira(size: 32, color: onSurface),
        displaySmall: _akira(size: 24, color: onSurface),
        headlineLarge: _akira(size: 22, weight: FontWeight.w700, color: onSurface),
        headlineMedium: _akira(size: 18, weight: FontWeight.w700, color: onSurface),
        headlineSmall: _akira(size: 15, weight: FontWeight.w700, color: onSurface),
        titleLarge: _inter(size: 20, weight: FontWeight.w600, color: onSurface),
        titleMedium: _inter(size: 16, weight: FontWeight.w600, color: onSurface),
        titleSmall: _inter(size: 14, weight: FontWeight.w600, color: onSurface),
        bodyLarge: _inter(size: 16, color: onSurface),
        bodyMedium: _inter(size: 14, color: onSurfaceVar),
        bodySmall: _inter(size: 12, color: onSurfaceVar),
        labelLarge: _inter(size: 14, weight: FontWeight.w600, color: onSurface),
        labelMedium: _inter(size: 12, weight: FontWeight.w500, color: onSurfaceVar),
        labelSmall: _inter(size: 11, weight: FontWeight.w500, letterSpacing: 0.5, color: onSurfaceVar),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        titleTextStyle: _akira(size: 18, weight: FontWeight.w700, color: onSurface),
        iconTheme: const IconThemeData(color: onSurface),
      ),
      iconTheme: const IconThemeData(color: onSurface, size: 24),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: SoftLiftTransitionsBuilder(),
        TargetPlatform.iOS: SoftLiftTransitionsBuilder(),
      }),
      dividerTheme: DividerThemeData(
        color: Colors.black.withAlpha((0.08 * 255).round()),
        thickness: 1,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: accentColor,
        unselectedItemColor: onSurfaceVar,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        indicatorColor: accentColor.withAlpha((0.12 * 255).round()),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return _inter(size: 11, weight: FontWeight.w600, color: accentColor);
          }
          return _inter(size: 11, weight: FontWeight.w500, color: onSurfaceVar);
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: accentColor, size: 24);
          }
          return const IconThemeData(color: onSurfaceVar, size: 24);
        }),
      ),
    );
  }
}
