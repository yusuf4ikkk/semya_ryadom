// =============================================================================
// profile_tab.dart — раздел «Профиль»: фото, имя, номер, тема, уведомления, код семьи
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../background/service.dart' show bgSupported;
import '../core/util.dart';
import '../services/device.dart';
import 'always_on.dart';
import 'theme.dart';
import '../state/app_state.dart';
import 'widgets.dart';

class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> with HiddenTabCache {
  final _name = TextEditingController(), _phone = TextEditingController();
  bool _saved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.read(context);
    if (_name.text.isEmpty) _name.text = s.myName;
    if (_phone.text.isEmpty) _phone.text = fmtPhone(s.myPhone);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = AppScope.read(context);
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final phone = s.checkPhone(_phone.text);
    if (phone == null) return;
    await s.saveMe(name, phone);
    _phone.text = fmtPhone(phone);
    setState(() => _saved = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _saved = false);
    });
  }

  Future<void> _photo() async {
    final s = AppScope.read(context);
    try {
      final data = await pickAvatar();
      if (data != null) await s.setAvatar(data);
    } catch (_) {
      s.toast('Не удалось открыть это фото. Попробуйте другое (JPG или PNG).');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return cachedTab(3, s.tab, () => _build(context, s));
  }

  Widget _build(BuildContext context, AppState s) {
    final p = context.pal;
    const gap = SizedBox(height: 14);

    return Narrow(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          MediaQuery.paddingOf(context).top + 76,
          16,
          MediaQuery.paddingOf(context).bottom + 110,
        ),
        children: [
          // Передача геолокации
          Glass(
            child: Row(
              children: [
                Icon(
                  s.sharing
                      ? Icons.sensors_rounded
                      : Icons.location_off_outlined,
                  color: s.sharing ? Palette.ok : p.mute,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.sharing
                            ? 'Вы передаёте геолокацию'
                            : 'Геолокация не передаётся',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        s.sharing
                            ? 'Семья видит, где вы'
                            : 'Включите, чтобы семья вас видела',
                        style: TextStyle(color: p.mute, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: s.sharing,
                  onChanged: (v) async {
                    if (!v) return s.stopSharing();
                    await s.startSharing();
                    // Чтобы передача не прерывалась, когда приложение закрыто
                    if (s.sharing && context.mounted) await offerAlwaysOn(context);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // Работает ли приложение всегда (Android): геолокация и уведомления в фоне
          if (bgSupported) ...[const AlwaysOnCard(), const SizedBox(height: 14)],

          // Мой профиль
          Glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Мой профиль'),
                Row(
                  children: [
                    Avatar(id: s.myId, name: s.myName, size: 72),
                    const SizedBox(width: 16),
                    Expanded(
                      child: SoftButton(
                        icon: Icons.photo_camera_outlined,
                        label: 'Фото',
                        onPressed: _photo,
                      ),
                    ),
                    if (s.myAvatar.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: SoftButton(
                          icon: Icons.delete_outline,
                          label: 'Удалить',
                          danger: true,
                          onPressed: () => s.setAvatar(''),
                        ),
                      ),
                    ],
                  ],
                ),
                gap,
                TextField(
                  controller: _name,
                  maxLength: 24,
                  decoration: const InputDecoration(
                    hintText: 'Ваше имя',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    hintText: 'Номер WhatsApp с кодом страны, +996…',
                  ),
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: _saved ? 'Сохранено' : 'Сохранить',
                  onPressed: _save,
                ),
                const SizedBox(height: 8),
                Text(
                  'Фото, имя и номер видят только члены семьи. По номеру родные найдут вас и напишут в WhatsApp.',
                  style: TextStyle(color: p.mute, fontSize: 13),
                ),
              ],
            ),
          ),
          gap,

          // Помощник: свой ключ Claude
          Glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Помощник (ИИ)'),
                Text(
                  'Помощник работает без ключа: команды («до работы», «где папа», «какая погода») — '
                  'прямо в телефоне, а на другие вопросы отвечает бесплатный ИИ Pollinations. '
                  'Ему уходит только текст вопроса — без имён, мест и координат семьи.\n'
                  'Необязательно: свой ключ Claude API (console.anthropic.com) — тогда отвечает Claude '
                  'и знает о семье больше (имена, места, заряд). Ключ хранится только на этом устройстве.',
                  style: TextStyle(color: p.mute, fontSize: 13),
                ),
                const SizedBox(height: 10),
                _AiKeyField(initial: s.aiKey, onSave: s.setAiKey),
              ],
            ),
          ),
          gap,

          // Оформление
          Glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Оформление'),
                SegmentedButton<ThemeMode>(
                  segments: const [
                    // Без иконок: на узком экране слова «Светлая»/«Тёмная» иначе переносятся
                    ButtonSegment(value: ThemeMode.system, label: Text('Авто')),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text('Светлая'),
                    ),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Тёмная')),
                  ],
                  selected: {s.themeMode},
                  onSelectionChanged: (v) => s.setTheme(v.first),
                  showSelectedIcon: false,
                ),
                const SizedBox(height: 8),
                Text(
                  '«Авто» — как в настройках телефона.',
                  style: TextStyle(color: p.mute, fontSize: 13),
                ),
              ],
            ),
          ),
          gap,

          // Уведомления
          Glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Уведомления'),
                Row(
                  children: [
                    const Expanded(child: Text('Радиус «рядом»')),
                    DropdownButton<int>(
                      value: s.radius,
                      underline: const SizedBox.shrink(),
                      borderRadius: BorderRadius.circular(14),
                      items: [
                        for (final r in [100, 200, 300, 500, 1000])
                          DropdownMenuItem(
                            value: r,
                            child: Text(fmtDist(r.toDouble())),
                          ),
                      ],
                      onChanged: (v) => v != null ? s.setRadius(v) : null,
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s.allPairs,
                  onChanged: s.setAllPairs,
                  title: const Text(
                    'Уведомлять, когда любые двое из семьи рядом (не только со мной)',
                    style: TextStyle(fontSize: 15),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: SoftButton(
                        icon: Icons.notifications_active_outlined,
                        label: 'Разрешить',
                        onPressed: () async {
                          final ok = await askNotifications();
                          s.toast(
                            ok ? 'Уведомления включены' : 'Уведомления запрещены. Включите их в настройках браузера или телефона.',
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SoftButton(
                        label: 'Проверить',
                        onPressed: () => notify(
                          'Проверка',
                          'Так будет выглядеть уведомление',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  kIsWeb
                      ? 'В браузере уведомления приходят, пока сайт открыт. Чтобы получать их всегда — даже когда приложение закрыто, — установите Android-приложение.'
                      : 'Уведомления о сообщениях, SOS, местах и «рядом» приходят, даже когда приложение закрыто: об этом напоминает значок «на связи» в шторке.',
                  style: TextStyle(color: p.mute, fontSize: 13),
                ),
              ],
            ),
          ),
          gap,

          // Код семьи
          Glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Код семьи'),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Clipboard.setData(
                      ClipboardData(text: pretty(s.code ?? '')),
                    );
                    s.toast('Код скопирован');
                  },
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.soft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      pretty(s.code ?? ''),
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: p.acc,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  icon: Icons.person_add_alt_1_outlined,
                  label: 'Пригласить родных',
                  onPressed: () => SharePlus.instance.share(
                    ShareParams(text: s.inviteText()),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Код работает и на сайте, и в приложении — это одна семья. Чтобы показать адрес и построить маршрут, '
                  'координаты (без имён и номеров) отправляются в открытые сервисы OpenStreetMap.',
                  style: TextStyle(color: p.mute, fontSize: 13),
                ),
                const SizedBox(height: 12),
                SoftButton(
                  icon: Icons.logout,
                  label: 'Выйти из семьи',
                  danger: true,
                  onPressed: () async {
                    if (await confirm(
                      context,
                      'Выйти из семьи? Передача остановится, а ваша запись, фото и переписка будут удалены.',
                      'Выйти',
                    )) {
                      await s.leave();
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Поле ключа Claude: скрыт точками, кнопки «Сохранить» и «Убрать»
class _AiKeyField extends StatefulWidget {
  const _AiKeyField({required this.initial, required this.onSave});
  final String initial;
  final Future<void> Function(String) onSave;

  @override
  State<_AiKeyField> createState() => _AiKeyFieldState();
}

class _AiKeyFieldState extends State<_AiKeyField> {
  late final _c = TextEditingController(text: widget.initial);
  bool _show = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.initial.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _c,
          obscureText: !_show,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: 'sk-ant-…',
            prefixIcon: const Icon(Icons.key_outlined),
            suffixIcon: IconButton(
              icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _show = !_show),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: SoftButton(
                label: 'Сохранить',
                onPressed: () async {
                  await widget.onSave(_c.text);
                  if (context.mounted) {
                    AppScope.read(context).toast(
                      _c.text.trim().isEmpty ? 'Ключ убран' : 'Ключ сохранён — помощник отвечает на любые вопросы',
                    );
                  }
                },
              ),
            ),
            if (has) ...[
              const SizedBox(width: 8),
              Expanded(
                child: SoftButton(
                  label: 'Убрать',
                  danger: true,
                  onPressed: () async {
                    _c.clear();
                    await widget.onSave('');
                  },
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
