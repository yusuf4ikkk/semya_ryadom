// =============================================================================
// theme.dart — оформление в стиле Telegram: светлая и тёмная («Ночь») темы
// =============================================================================

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Наши цвета (как CSS-переменные сайта)
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.bg,
    required this.ink,
    required this.mute,
    required this.line,
    required this.glass,
    required this.glassHi,
    required this.glassLine,
    required this.field,
    required this.bubble,
    required this.acc,
    required this.sel,
    required this.soft,
    required this.soft2,
    required this.grad,
    required this.blobs,
  });

  final Color bg,
      ink,
      mute,
      line,
      glass,
      glassHi,
      glassLine,
      field,
      bubble,
      acc,
      sel,
      soft,
      soft2;
  final List<Color> grad, blobs;

  static const ok = Color(0xFF3FB24B);
  static const near = Color(0xFFF59F2A);
  static const danger = Color(0xFFEF4444);
  static const wa = Color(0xFF25D366);

  static const light = Palette(
    bg: Color(0xFFEEF3F9),
    ink: Color(0xFF0F1419),
    mute: Color(0xFF66707A),
    line: Color(0x140F1419),
    glass: Color(0x94FFFFFF),
    glassHi: Color(0xC7FFFFFF),
    glassLine: Color(0xBFFFFFFF),
    field: Color(0x1F6E829B),
    bubble: Color(0xEBFFFFFF),
    acc: Color(0xFF3390EC),
    sel: Color(0xFF3390EC),
    soft: Color(0x1A3390EC),
    soft2: Color(0x333390EC),
    grad: [Color(0xFF3EC3FF), Color(0xFF2AABEE), Color(0xFF2482E5)],
    blobs: [Color(0xFF6FD0FF), Color(0xFF9D8CFF), Color(0xFF5EE6C8)],
  );

  static const dark = Palette(
    bg: Color(0xFF0A1119),
    ink: Color(0xFFF3F6F9),
    mute: Color(0xFF8B9BAD),
    line: Color(0x12FFFFFF),
    glass: Color(0x8C17212B),
    glassHi: Color(0xC717212B),
    glassLine: Color(0x14FFFFFF),
    field: Color(0x0FFFFFFF),
    bubble: Color(0xF01E2A38),
    acc: Color(0xFF6AB3F3),
    sel: Color(0xFF2B5278),
    soft: Color(0x1F6AB3F3),
    soft2: Color(0x386AB3F3),
    grad: [Color(0xFF4FB4F5), Color(0xFF3A8FD9), Color(0xFF2B6CB3)],
    blobs: [Color(0xFF1B4F80), Color(0xFF3A2C74), Color(0xFF0D5A5A)],
  );

  LinearGradient get gradient => LinearGradient(
    colors: grad,
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(ThemeExtension<Palette>? other, double t) =>
      t < .5 ? this : (other as Palette? ?? this);
}

extension PaletteX on BuildContext {
  Palette get pal => Theme.of(this).extension<Palette>()!;
}

ThemeData buildTheme(Brightness b) {
  final p = b == Brightness.dark ? Palette.dark : Palette.light;
  final base = ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: ColorScheme.fromSeed(
      seedColor: p.acc,
      brightness: b,
      primary: p.acc,
    ),
    scaffoldBackgroundColor: p.bg,
  );
  return base.copyWith(
    extensions: [p],
    textTheme: GoogleFonts.onestTextTheme(base.textTheme)
        .apply(bodyColor: p.ink, displayColor: p.ink),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.field,
      hintStyle: TextStyle(color: p.mute),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.acc, width: 2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
