// =============================================================================
// widgets.dart — общие элементы: стекло как в iPhone, аватарки, кнопки,
// голосовой ввод, доступ к состоянию. Цвета однотонные — без градиентов.
// =============================================================================

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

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

/// Фон экрана — спокойный однотонный, как системный фон iOS
class Backdrop extends StatelessWidget {
  const Backdrop({super.key});

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: context.pal.bg, child: const SizedBox.expand());
}

/// Стекло в духе iPhone: сильное размытие того, что под ним, чуть ярче цвета
/// (насыщенность), полупрозрачная заливка, тонкая светлая кромка и мягкая тень.
/// blur: false — без размытия (над спокойным фоном оно незаметно, а стоит дорого).
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = const EdgeInsets.all(18),
    this.blur = false,
    this.color,
    this.strong = false,
  });

  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final bool blur;
  final bool strong; // плотнее (островок, шапка)
  final Color? color;

  // Матрица насыщенности ×1.8 — цвета под стеклом становятся сочнее, как в iOS
  static const _saturate = ColorFilter.matrix(<double>[
    1.6, -0.5, -0.1, 0, 0, //
    -0.2, 1.4, -0.2, 0, 0, //
    -0.2, -0.5, 1.7, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final shape = BorderRadius.circular(radius);
    final fill =
        color ??
        (strong
            ? p.glass.withValues(alpha: (p.glass.a + .12).clamp(0, 1))
            : p.glass);
    Widget box = Container(
      padding: padding,
      decoration: BoxDecoration(color: fill, borderRadius: shape),
      foregroundDecoration: BoxDecoration(
        borderRadius: shape,
        border: Border.all(color: p.glassEdge, width: .8),
      ), // светлая кромка
      child: child,
    );
    if (blur) {
      box = ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.compose(
            outer: _saturate,
            inner: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          ),
          child: box,
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: p.glassShadow,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: box,
    );
  }
}

/// Скрытый раздел не перестраивается: отдаём прошлый виджет — Flutter его не трогает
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

/// Заголовок раздела в карточке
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

/// Аватарка: фото или первая буква на однотонном цвете; точка «в сети»
class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.id,
    required this.name,
    this.size = 50,
    this.live = false,
    this.icon,
  });

  final String id, name;
  final double size;
  final bool live;
  final IconData? icon; // вместо буквы (например, «Семья», группа)

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final bytes = icon == null ? state.avatarOf(id) : null;
    final circle = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: avatarColors[colorIdx(id)][1],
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
            )
          : icon != null
          ? Icon(icon, color: Colors.white, size: size * .5)
          : Text(
              initial(name),
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: size * .4,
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
                    ? Colors.black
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

/// Главная кнопка — однотонная синяя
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
    final bg = danger ? Palette.danger : context.pal.acc;
    return Material(
      color: onPressed == null ? bg.withValues(alpha: .5) : bg,
      borderRadius: BorderRadius.circular(14),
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
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Тихая кнопка (синяя на светлом) или красная (danger)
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

/* ---------- Голосовой ввод ---------- */

final _speech = SpeechToText();
bool? _speechOk;

/// Кнопка микрофона: говорите — текст появляется в поле ввода
class MicButton extends StatefulWidget {
  const MicButton({
    super.key,
    required this.controller,
    this.onDone,
    this.size = 42,
  });

  final TextEditingController controller;
  final VoidCallback? onDone; // договорил (можно сразу отправить)
  final double size;

  @override
  State<MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<MicButton>
    with SingleTickerProviderStateMixin {
  bool _on = false;
  String _before = '';
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void dispose() {
    _pulse.dispose();
    if (_on) _speech.stop();
    super.dispose();
  }

  Future<void> _toggle() async {
    final s = AppScope.read(context);
    if (_on) {
      await _speech.stop();
      return _stopped();
    }
    _speechOk ??= await _speech.initialize(
      onStatus: (st) {
        if ((st == 'done' || st == 'notListening') && mounted && _on) {
          _stopped();
        }
      },
      onError: (_) {
        if (mounted && _on) _stopped();
      },
    );
    if (_speechOk != true) {
      s.toast(
        'Голосовой ввод недоступен: разрешите доступ к микрофону (в браузере — откройте сайт в Chrome).',
      );
      return;
    }
    _before = widget.controller.text.trim();
    setState(() => _on = true);
    _pulse.repeat(reverse: true);
    await _speech.listen(
      onResult: (r) {
        final text = r.recognizedWords;
        widget.controller.text = _before.isEmpty ? text : '$_before $text';
        widget.controller.selection = TextSelection.collapsed(
          offset: widget.controller.text.length,
        );
        if (r.finalResult) _stopped();
      },
      listenOptions: SpeechListenOptions(
        localeId: 'ru_RU',
        partialResults: true,
        listenMode: ListenMode.dictation,
        pauseFor: const Duration(seconds: 3),
      ),
    );
  }

  void _stopped() {
    if (!_on) return;
    _pulse.stop();
    setState(() => _on = false);
    if (widget.controller.text.trim().isNotEmpty) widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Tooltip(
      message: _on ? 'Остановить' : 'Сказать голосом',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _toggle,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, child) => Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _on ? Palette.danger : p.field,
              boxShadow: _on
                  ? [
                      BoxShadow(
                        color: Palette.danger.withValues(alpha: .35),
                        blurRadius: 6 + 12 * _pulse.value,
                        spreadRadius: 2 * _pulse.value,
                      ),
                    ]
                  : null,
            ),
            child: child,
          ),
          child: Icon(
            _on ? Icons.stop_rounded : Icons.mic_none_rounded,
            color: _on ? Colors.white : p.ink,
            size: widget.size * .5,
          ),
        ),
      ),
    );
  }
}
