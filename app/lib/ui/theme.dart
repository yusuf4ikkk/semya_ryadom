// =============================================================================
// theme.dart — оформление: однотонные цвета Telegram (без градиентов)
// и «стекло» в духе iPhone. Темы: светлая и тёмная.
// =============================================================================

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Наши цвета
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.bg,
    required this.ink,
    required this.mute,
    required this.line,
    required this.glass,
    required this.glassEdge,
    required this.glassShadow,
    required this.field,
    required this.bubble,
    required this.mine,
    required this.acc,
    required this.sel,
    required this.soft,
    required this.soft2,
    required this.read,
  });

  final Color bg; // фон экрана
  final Color ink, mute, line; // текст, второстепенный текст, разделители
  final Color glass; // заливка стекла
  final Color glassEdge; // светлая кромка стекла
  final Color glassShadow; // мягкая тень под стеклом
  final Color field; // поля ввода и строки в карточках
  final Color bubble, mine; // пузыри: чужие и мои
  final Color acc; // фирменный синий Telegram
  final Color sel; // выделение
  final Color soft, soft2; // лёгкая синяя заливка
  final Color read; // две галочки «прочитано»

  static const ok = Color(0xFF34C759); // зелёный iOS
  static const near = Color(0xFFFF9500); // оранжевый iOS
  static const danger = Color(0xFFFF3B30); // красный iOS
  static const wa = Color(0xFF25D366);

  static const light = Palette(
    bg: Color(0xFFF2F2F7), // системный серый фон iOS
    ink: Color(0xFF000000),
    mute: Color(0xFF8A8A8E),
    line: Color(0x1F3C3C43),
    glass: Color(0xB8FFFFFF), // белое стекло ~72%
    glassEdge: Color(0x99FFFFFF),
    glassShadow: Color(0x14000000),
    field: Color(0x1F767680), // как поля iOS
    bubble: Color(0xFFFFFFFF),
    mine: Color(0xFF3390EC),
    acc: Color(0xFF3390EC),
    sel: Color(0xFF3390EC),
    soft: Color(0x1A3390EC),
    soft2: Color(0x293390EC),
    read: Color(0xFF7FD3FF),
  );

  static const dark = Palette(
    bg: Color(0xFF000000),
    ink: Color(0xFFFFFFFF),
    mute: Color(0xFF8D8D93),
    line: Color(0x29545458),
    glass: Color(0xB01C1C1E), // тёмное стекло ~69%
    glassEdge: Color(0x24FFFFFF),
    glassShadow: Color(0x66000000),
    field: Color(0x3D767680),
    bubble: Color(0xFF1C1C1E),
    mine: Color(0xFF2B6CB3),
    acc: Color(0xFF4AA3F7),
    sel: Color(0xFF2B5278),
    soft: Color(0x1F4AA3F7),
    soft2: Color(0x334AA3F7),
    read: Color(0xFF9FE0FF),
  );

  /// Стекло плотнее — для браузера, где оно без размытия (см. frostedGlass)
  Palette solidGlass() => Palette(
    bg: bg,
    ink: ink,
    mute: mute,
    line: line,
    glass: glass.withValues(alpha: .94),
    glassEdge: glassEdge,
    glassShadow: glassShadow,
    field: field,
    bubble: bubble,
    mine: mine,
    acc: acc,
    sel: sel,
    soft: soft,
    soft2: soft2,
    read: read,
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

/// Размытие «стекла» пересчитывается каждый кадр (карта, прокрутка чата) и в браузере
/// сильно тормозит на телефонах. Там стекло без размытия, зато плотнее.
const frostedGlass = !kIsWeb;

/// Темы считаются один раз (раньше — заново при каждом обновлении экрана)
final lightTheme = buildTheme(Brightness.light);
final darkTheme = buildTheme(Brightness.dark);

ThemeData buildTheme(Brightness b) {
  final p = b == Brightness.dark ? Palette.dark : Palette.light;
  final base = ThemeData(
    useMaterial3: true,
    brightness: b,
    fontFamily: 'Onest', // шрифт внутри приложения (pubspec.yaml)
    colorScheme: ColorScheme.fromSeed(
      seedColor: p.acc,
      brightness: b,
      primary: p.acc,
      surface: b == Brightness.dark ? const Color(0xFF1C1C1E) : Colors.white,
    ),
    scaffoldBackgroundColor: p.bg,
    splashFactory: InkSparkle.splashFactory,
  );
  return base.copyWith(
    extensions: [frostedGlass ? p : p.solidGlass()],
    textTheme: base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink),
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
        borderSide: BorderSide(color: p.acc, width: 1.5),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: b == Brightness.dark
          ? const Color(0xFF1C1C1E)
          : Colors.white,
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android:
            CupertinoPageTransitionsBuilder(), // переходы «как на iPhone»
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
