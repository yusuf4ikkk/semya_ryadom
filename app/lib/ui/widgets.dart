// =============================================================================
// widgets.dart — общие элементы: стекло, фон, аватарки, кнопки, доступ к состоянию
// =============================================================================

import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/util.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// Доступ к состоянию приложения из любого виджета: AppScope.of(context)
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext c) =>
      c.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// Цветные размытые пятна под стеклом
class Backdrop extends StatelessWidget {
  const Backdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget blob(Alignment a, double size, Color c) => Align(
      alignment: a,
      child: FractionallySizedBox(
        widthFactor: size,
        child: AspectRatio(
          aspectRatio: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [c.withValues(alpha: .6), c.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      ),
    );
    return RepaintBoundary(
      child: ColoredBox(
        color: p.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            blob(const Alignment(-1.4, -1.2), 1.6, p.blobs[0]),
            blob(const Alignment(1.5, -.1), 1.4, p.blobs[1]),
            blob(const Alignment(-.3, 1.5), 1.5, p.blobs[2]),
          ],
        ),
      ),
    );
  }
}

/// Матовое стекло: полупрозрачная заливка + светлая кромка.
/// Настоящее размытие (blur: true) — дорогая операция, поэтому только там, где под стеклом
/// движется содержимое (карта, лента сообщений). Над спокойным фоном оно незаметно — не тратим силы.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = const EdgeInsets.all(18),
    this.strong = false,
    this.blur = false,
    this.color,
  });

  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final bool strong, blur;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? (strong || blur ? p.glassHi : p.glass),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: p.glassLine),
      ),
      child: child,
    );
    if (!blur) return box;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: box,
      ),
    );
  }
}

/// Скрытый раздел не перестраивается: отдаём прошлый виджет — Flutter его не трогает.
/// Так обновления семьи (каждые несколько секунд) перерисовывают только открытый раздел.
mixin HiddenTabCache<T extends StatefulWidget> on State<T> {
  Widget? _cached;

  Widget cachedTab(int index, int current, Widget Function() build) {
    if (index != current && _cached != null) return _cached!;
    return _cached = build();
  }
}

/// Узкая колонка по центру на широком экране (планшет, компьютер)
class Narrow extends StatelessWidget {
  const Narrow({super.key, required this.child, this.max = 720});
  final Widget child;
  final double max;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: max),
      child: child,
    ),
  );
}

/// Заголовок раздела в карточке (голубой, как в настройках Telegram)
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: TextStyle(
        color: context.pal.acc,
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
    ),
  );
}

/// Аватарка: фото или первая буква на градиенте Telegram; точка «в сети»
class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.id,
    required this.name,
    this.size = 50,
    this.live = false,
    this.ring = false,
  });

  final String id, name;
  final double size;
  final bool live, ring;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final bytes = state.avatarOf(id);
    final colors = avatarColors[colorIdx(id)];
    Widget circle = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        border: ring ? Border.all(color: context.pal.acc, width: 3) : null,
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: bytes != null
          ? Image.memory(
              bytes,
              key: ValueKey(state.avatarKey(id)),
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                  .round(),
            ) // расшифровка в размере показа
          : Text(
              initial(name),
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: size * .38,
              ),
            ),
    );
    if (!live) return circle;
    final dot = size * .28;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        circle,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: dot,
            height: dot,
            decoration: BoxDecoration(
              color: Palette.ok,
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF17212B)
                    : Colors.white,
                width: 2.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Главная кнопка — голубой градиент Telegram
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: danger
            ? const LinearGradient(colors: [Color(0xFFFF7A7A), Palette.danger])
            : p.gradient,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: (danger ? Palette.danger : p.acc).withValues(alpha: .35),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: SizedBox(
            height: 50,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: Colors.white, size: 22),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Тихая кнопка (голубая на светлом фоне) или красная (danger)
class SoftButton extends StatelessWidget {
  const SoftButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.danger = false,
    this.height = 50,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool danger;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final fg = danger ? Palette.danger : p.acc;
    return Material(
      color: danger ? Palette.danger.withValues(alpha: .12) : p.soft,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onPressed,
        child: SizedBox(
          height: height,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, color: fg, size: 20),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Подтверждение «Отмена / Да»
Future<bool> confirm(
  BuildContext context,
  String text,
  String yes, {
  bool danger = true,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Отмена'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(
            yes,
            style: TextStyle(
              color: danger ? Palette.danger : null,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
  return r == true;
}
