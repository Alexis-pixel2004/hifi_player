// app_theme.dart — Paleta AMOLED oscura centralizada
// Ubicación: lib/core/theme/app_theme.dart
// Importar con: import '../../core/theme/app_theme.dart'; (ajustar
// la profundidad de '../' según desde qué carpeta se importe)

import 'package:flutter/material.dart';

// ── Colores base AMOLED ──────────────────────────────────────────────────────
const Color kFondo = Color(0xFF000000); // Negro puro AMOLED
const Color kSurface = Color(0xFF0D0D0D); // Cards/contenedores
const Color kSurface2 = Color(0xFF1A1A1A); // Superficie elevada
const Color kDivider = Color(0xFF2A2A2A); // Separadores sutiles
const Color kCyan = Color(0xFF00BCD4); // Acento principal
const Color kCyanDim = Color(0xFF006978); // Acento apagado
const Color kTextoPrimario = Color(0xFFECECEC); // Texto principal
const Color kTextoSecundario = Color(0xFF7A8A8E); // Texto secundario
const Color kTextoTerciario = Color(0xFF3D4F53); // Texto muy apagado

ThemeData buildAmoledTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: kFondo,
    colorScheme: const ColorScheme.dark(
      primary: kCyan,
      surface: kSurface,
      onPrimary: Colors.black,
      onSurface: kTextoPrimario,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: kFondo,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      iconTheme: IconThemeData(color: kTextoPrimario),
      titleTextStyle: TextStyle(
        color: kTextoPrimario,
        fontWeight: FontWeight.bold,
        fontSize: 16,
        letterSpacing: 0.5,
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Colors.black,
      unselectedLabelColor: kTextoSecundario,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: kCyan,
      inactiveTrackColor: kSurface2,
      thumbColor: kCyan,
      overlayColor: kCyan.withOpacity(0.15),
    ),
  );
}
