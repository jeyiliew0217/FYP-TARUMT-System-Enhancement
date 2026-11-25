import 'package:flutter/material.dart';

class PortalTheme {
  final Color sidebarBg;
  final Color primary;
  final Color primaryHover;
  final Color primaryLight;
  final LinearGradient gradient;

  const PortalTheme({
    required this.sidebarBg,
    required this.primary,
    required this.primaryHover,
    required this.primaryLight,
    required this.gradient,
  });
}

class AppThemes {
  static const Color background = Color(0xFFF5F0E8);
  static const Color surface = Colors.white;
  static const Color surfaceAlt = Color(0xFFF8F5EF);
  static const Color cardBorder = Color(0xFFD4C9B4);
  static const Color divider = Color(0xFFF0EBE1);
  static const Color textDark = Color(0xFF0F1F3D);
  static const Color textMuted = Color(0xFF64748B);
  static const Color textLight = Color(0xFF94A3B8);

  static const PortalTheme studentTheme = PortalTheme(
    sidebarBg: Color(0xFF0F1F3D),
    primary: Color(0xFF1D4ED8),
    primaryHover: Color(0xFF1E40AF),
    primaryLight: Color(0xFFDBEAFE),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF1E3A8A), Color(0xFF1D4ED8), Color(0xFF1E3A8A)],
    ),
  );

  static const PortalTheme staffTheme = PortalTheme(
    sidebarBg: Color(0xFF7F1D1D),
    primary: Color(0xFFB91C1C),
    primaryHover: Color(0xFF991B1B),
    primaryLight: Color(0xFFFEE2E2),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF7F1D1D), Color(0xFFB91C1C), Color(0xFF7F1D1D)],
    ),
  );

  static ThemeData getThemeData(PortalTheme portalTheme) {
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: background,
      primaryColor: portalTheme.primary,
      colorScheme: ColorScheme.fromSeed(
        seedColor: portalTheme.primary,
        primary: portalTheme.primary,
        surface: surface,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: portalTheme.sidebarBg,
        foregroundColor: const Color(0xFFF5F0E8),
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: cardBorder, width: 1),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}
