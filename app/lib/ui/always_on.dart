// =============================================================================
// always_on.dart — «Работать всегда»: чтобы геолокация и уведомления приходили,
// даже когда приложение закрыто (Android).
//
// Пошагово: уведомления → геолокация «Разрешить всегда» → батарея без ограничений →
// автозапуск (Xiaomi, Huawei, OPPO, vivo…). После каждого шага, вернувшись из
// настроек, проверяем снова и ставим галочку.
// Передачу геолокации человек по-прежнему включает и выключает сам, а значок
// в шторке всегда показывает, что приложение на связи.
// =============================================================================

import 'package:flutter/material.dart';

import '../background/service.dart' show bgStart, bgSupported;
import '../core/store.dart';
import '../services/device.dart' show askNotifications;
import '../services/power.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Предложить настройку, если что-то мешает работе в фоне.
/// once: показать один раз (при первом входе), а не после каждого включения передачи.
Future<void> offerAlwaysOn(BuildContext context, {bool once = false}) async {
  if (!bgSupported) return;
  if (once && Store.get('alwaysAsked') == '1') return;
  final s = AppScope.read(context);
  final st = await bgStatus();
  final missing =
      !st.battery || !st.notifications || (s.sharing && !st.location);
  if (!missing || !context.mounted) return;
  await Store.set('alwaysAsked', '1');
  if (!context.mounted) return;
  await showAlwaysOnSheet(context);
}

Future<void> showAlwaysOnSheet(BuildContext context) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => const _AlwaysOnSheet(),
);

class _AlwaysOnSheet extends StatefulWidget {
  const _AlwaysOnSheet();

  @override
  State<_AlwaysOnSheet> createState() => _AlwaysOnSheetState();
}

class _AlwaysOnSheetState extends State<_AlwaysOnSheet> {
  BgStatus? _st;
  String _maker = '';
  bool _autostartSeen = Store.get('autostartSeen') == '1';
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // Вернулись из настроек — проверить ещё раз
    _life = AppLifecycleListener(onResume: _check);
    _check();
    manufacturer().then((m) {
      if (mounted) setState(() => _maker = m);
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final st = await bgStatus();
    if (mounted) setState(() => _st = st);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = AppScope.of(context);
    final st = _st;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Работать всегда',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Чтобы уведомления приходили и семья видела, где вы, даже когда приложение '
            'закрыто или телефон перезагрузился, разрешите четыре вещи.',
            style: TextStyle(color: p.mute),
          ),
          const SizedBox(height: 14),
          if (st == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            _Step(
              done: st.notifications,
              icon: Icons.notifications_active_outlined,
              title: 'Уведомления',
              hint: 'Сообщения, SOS, «рядом» и места.',
              button: 'Разрешить',
              onTap: () async {
                if (!await askNotifications()) await openAppSettings();
                _check();
              },
            ),
            _Step(
              done: st.location,
              icon: Icons.my_location_rounded,
              title: 'Геолокация «Разрешить всегда»',
              hint: s.sharing
                  ? 'В открывшемся окне выберите «Разрешить в любом режиме» (или «Всегда»).'
                  : 'Нужна, когда вы передаёте геолокацию. Выберите «Разрешить в любом режиме».',
              button: 'Разрешить',
              onTap: () async {
                // Разрешили — служба с геолокацией сможет запускаться и после перезагрузки
                if (await askAlwaysLocation() && s.sharing) {
                  await bgStart(location: true);
                }
                _check();
              },
            ),
            _Step(
              done: st.battery,
              icon: Icons.battery_charging_full_rounded,
              title: 'Батарея без ограничений',
              hint: 'Иначе телефон усыпляет приложение, и связь с семьёй пропадает.',
              button: 'Разрешить',
              onTap: () async {
                await askBatteryUnrestricted();
                _check();
              },
            ),
            if (needsAutostart(_maker))
              _Step(
                done: _autostartSeen,
                icon: Icons.restart_alt_rounded,
                title: 'Автозапуск',
                hint:
                    'На вашем телефоне включите «Автозапуск» для «Орунбековы», а в «Контроле активности» '
                    'выберите «Нет ограничений».',
                button: 'Открыть',
                onTap: () async {
                  await openAutostart();
                  await Store.set('autostartSeen', '1');
                  setState(() => _autostartSeen = true);
                },
              ),
          ],
          const SizedBox(height: 8),
          Text(
            'Значок «Орунбековы» в шторке — знак, что приложение на связи. '
            'Передачу геолокации можно выключить в любой момент.',
            style: TextStyle(color: p.mute, fontSize: 13),
          ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Готово'),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.done,
    required this.icon,
    required this.title,
    required this.hint,
    required this.button,
    required this.onTap,
  });

  final bool done;
  final IconData icon;
  final String title, hint, button;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle_rounded : icon,
            color: done ? Palette.ok : p.acc,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(hint, style: TextStyle(color: p.mute, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          done
              ? Text('Готово', style: TextStyle(color: Palette.ok, fontSize: 13))
              : TextButton(onPressed: onTap, child: Text(button)),
        ],
      ),
    );
  }
}

/// Карточка в «Профиле»: работает ли приложение всегда, и кнопка «Настроить»
class AlwaysOnCard extends StatefulWidget {
  const AlwaysOnCard({super.key});

  @override
  State<AlwaysOnCard> createState() => _AlwaysOnCardState();
}

class _AlwaysOnCardState extends State<AlwaysOnCard> {
  BgStatus? _st;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _check);
    _check();
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final st = await bgStatus();
    if (mounted) setState(() => _st = st);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = AppScope.of(context);
    final st = _st;
    if (st == null) return const SizedBox.shrink();
    final ok = st.battery && st.notifications && (!s.sharing || st.location);
    return Glass(
      child: Row(
        children: [
          Icon(
            ok ? Icons.verified_rounded : Icons.warning_amber_rounded,
            color: ok ? Palette.ok : Palette.near,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ok ? 'Работает всегда' : 'Может засыпать в фоне',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  ok
                      ? 'Уведомления${s.sharing ? ' и геолокация' : ''} — даже когда приложение закрыто'
                      : 'Уведомления${s.sharing ? ' и геолокация' : ''} могут пропадать, когда приложение закрыто',
                  style: TextStyle(color: p.mute, fontSize: 13),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () async {
              await showAlwaysOnSheet(context);
              _check();
            },
            child: Text(ok ? 'Проверить' : 'Настроить'),
          ),
        ],
      ),
    );
  }
}
