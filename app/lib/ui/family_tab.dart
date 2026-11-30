// =============================================================================
// family_tab.dart — раздел «Семья»: поиск по имени или номеру, список родных,
// места семьи («Дом», «Школа»…) с уведомлениями о приходе и уходе
// =============================================================================

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/alerts.dart';
import '../core/models.dart';
import '../core/util.dart';
import '../services/geo.dart';
import '../state/app_state.dart';
import 'map_tab.dart' show batteryText, statusText;
import 'theme.dart';
import 'widgets.dart';

class FamilyTab extends StatefulWidget {
  const FamilyTab({super.key});

  @override
  State<FamilyTab> createState() => _FamilyTabState();
}

class _FamilyTabState extends State<FamilyTab> with HiddenTabCache {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// Поиск по имени или номеру (в т. ч. местная запись: 0555…, 8 900…)
  static bool matches(Member m, String q) {
    if (q.isEmpty) return true;
    if (m.name.toLowerCase().contains(q.toLowerCase())) return true;
    final qd = digits(q);
    if (qd.length < 3 || m.phone.isEmpty) return false;
    if (m.phone.contains(qd)) return true;
    final core = qd.replaceFirst(RegExp(r'^[08]+'), '');
    return core.length >= 6 && m.phone.contains(core);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return cachedTab(2, s.tab, () => _build(context, s));
  }

  Widget _build(BuildContext context, AppState s) {
    final p = context.pal;
    final q = _q.text.trim();
    final all = s.members.values.toList()
      ..sort(
        (a, b) => a.id == s.myId
            ? -1
            : (b.id == s.myId ? 1 : a.name.compareTo(b.name)),
      );
    final shown = all.where((m) => matches(m, q)).toList();
    final mine = s.members[s.myId];

    return Narrow(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          MediaQuery.paddingOf(context).top + 76,
          16,
          MediaQuery.paddingOf(context).bottom + 110,
        ),
        children: [
          // --- Родные ---
          Glass(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: TextField(
                    controller: _q,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) {
                      if (shown.isNotEmpty) s.openMember(shown.first.id);
                    },
                    decoration: InputDecoration(
                      hintText: 'Поиск: имя или номер WhatsApp',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: q.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(_q.clear),
                            ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(99),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                if (all.length < 2 && q.isEmpty)
                  _hint(
                    p,
                    'Пока вы одни. Нажмите «Пригласить родных» и отправьте ссылку.',
                  ),
                if (q.isNotEmpty && shown.isEmpty)
                  _hint(p, 'Никого не найдено. Проверьте имя или номер.'),
                for (final m in shown) _row(context, s, m, mine),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            icon: Icons.person_add_alt_1_outlined,
            label: 'Пригласить родных',
            onPressed: () =>
                SharePlus.instance.share(ShareParams(text: s.inviteText())),
          ),
          const SizedBox(height: 18),

          // --- Места ---
          Glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(child: SectionTitle('Места семьи')),
                    TextButton.icon(
                      onPressed: () => showAddPlace(context, s),
                      icon: const Icon(Icons.add_location_alt_outlined),
                      label: const Text('Добавить'),
                    ),
                  ],
                ),
                if (s.places.isEmpty)
                  Text(
                    'Добавьте «Дом», «Школу», «Работу» — и приложение сообщит, когда кто-то из родных пришёл или ушёл.',
                    style: TextStyle(color: p.mute, fontSize: 14),
                  ),
                for (final pl in s.places.values) _placeRow(context, s, pl),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _hint(Palette p, String t) => Padding(
    padding: const EdgeInsets.all(14),
    child: Text(t, style: TextStyle(color: p.mute)),
  );

  Widget _placeRow(BuildContext context, AppState s, Place pl) {
    final p = context.pal;
    final here = s.members.values
        .where((m) => m.active && AlertEngine.placeOf(m, [pl]) != null)
        .map((m) => m.id == s.myId ? 'вы' : m.name)
        .toList();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: p.field,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            s.setTab(0);
            s.mapCmds.add((
              center: (lat: pl.lat, lng: pl.lng),
              zoom: 16,
              fit: null,
            ));
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: p.soft2,
                  child: Icon(_placeIcon(pl.name), color: p.acc),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pl.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        here.isEmpty
                            ? 'радиус ${fmtDist(pl.r.toDouble())} · никого нет'
                            : 'сейчас здесь: ${here.join(', ')}',
                        style: TextStyle(
                          fontSize: 13,
                          color: here.isEmpty ? p.mute : p.acc,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Удалить место',
                  icon: Icon(Icons.delete_outline, color: p.mute),
                  onPressed: () async {
                    if (await confirm(
                      context,
                      'Удалить место «${pl.name}» для всей семьи?',
                      'Удалить',
                    )) {
                      s.removePlace(pl.id);
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, AppState s, Member m, Member? mine) {
    final p = context.pal;
    final sel = m.id == s.selected;
    final fg = sel ? Colors.white : null;
    final sub = sel ? Colors.white70 : p.mute;
    double? d;
    if (m.active && mine != null && mine.active && m.id != s.myId) {
      d = dist(mine.pos!, m.pos!);
    }
    final near = d != null && d <= s.radius;
    final addr = s.addrText(m.id);
    final bat = batteryText(s, m);
    final place = m.active ? s.placeOf(m) : null;
    final speed = s.speedKmh(m.id);
    final level = m.id == s.myId ? s.batLevel : m.bat;
    final chg = m.id == s.myId ? s.batCharging : m.chg;
    final status = place != null
        ? 'сейчас: ${place.name}'
        : (speed != null ? 'в пути · ${speed.round()} км/ч' : statusText(m));

    return Material(
      color: sel
          ? p.sel
          : (near ? Palette.near.withValues(alpha: .16) : Colors.transparent),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => s.openMember(m.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Avatar(id: m.id, name: m.name, live: m.active),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.id == s.myId ? '${m.name} (вы)' : m.name,
                      style: TextStyle(fontWeight: FontWeight.w600, color: fg),
                    ),
                    Text(
                      '$status${m.phone.isNotEmpty ? ' · ${fmtPhone(m.phone)}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: sel ? sub : (m.active ? p.acc : p.mute),
                      ),
                    ),
                    if (addr != null)
                      Row(
                        children: [
                          Icon(Icons.place_outlined, size: 14, color: sub),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              addr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: fg ?? p.ink.withValues(alpha: .75),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (d != null)
                    Text(
                      fmtDist(d),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: sub,
                      ),
                    ),
                  if (bat != null && level != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          chg ? Icons.bolt : Icons.battery_std,
                          size: 16,
                          color: sel
                              ? sub
                              : (chg
                                    ? Palette.ok
                                    : (level < 20 ? Palette.danger : p.mute)),
                        ),
                        Text(
                          '$level%',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: sub,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData _placeIcon(String name) {
  final n = name.toLowerCase();
  if (n.contains('дом')) return Icons.home_outlined;
  if (n.contains('школ') || n.contains('учеб') || n.contains('универ')) {
    return Icons.school_outlined;
  }
  if (n.contains('сад')) return Icons.child_care_outlined;
  if (n.contains('работ') || n.contains('офис')) return Icons.work_outline;
  if (n.contains('бабуш') || n.contains('дедуш')) return Icons.elderly_outlined;
  return Icons.place_outlined;
}

/// Окно «Добавить место»: название, радиус, где — моё место или центр карты
Future<void> showAddPlace(BuildContext context, AppState s) async {
  final name = TextEditingController();
  var r = 150;
  var atMe = s.myPos != null;
  final addrQ = TextEditingController();
  List<({String name, Pos p})> found = const [];
  ({String name, Pos p})? picked;
  var searching = false;
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.viewInsetsOf(c).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Новое место',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: name,
              maxLength: 24,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Название',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final n in [
                  'Дом',
                  'Школа',
                  'Работа',
                  'Садик',
                  'У бабушки',
                ])
                  ActionChip(
                    label: Text(n),
                    onPressed: () => set(() => name.text = n),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const Text('Радиус', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 100, label: Text('100 м')),
                ButtonSegment(value: 150, label: Text('150 м')),
                ButtonSegment(value: 300, label: Text('300 м')),
                ButtonSegment(value: 500, label: Text('500 м')),
              ],
              selected: {r},
              showSelectedIcon: false,
              onSelectionChanged: (v) => set(() => r = v.first),
            ),
            const SizedBox(height: 14),
            const Text('Адрес', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextField(
              controller: addrQ,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Найти адрес, например «Чуй 114»',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: searching
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
              ),
              onSubmitted: (q) async {
                set(() => searching = true);
                final res = await searchAddress(
                  q,
                  near: s.myPos ?? s.mapCenter,
                );
                set(() {
                  searching = false;
                  found = res;
                  if (res.isEmpty) {
                    s.toast(
                      'Адрес не найден — уточните, например добавьте город',
                    );
                  }
                });
              },
            ),
            for (final f in found)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  picked == f ? Icons.check_circle : Icons.place_outlined,
                  color: picked == f ? c.pal.acc : c.pal.mute,
                ),
                title: Text(
                  f.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => set(() => picked = f),
              ),
            const SizedBox(height: 8),
            if (picked == null)
              const Text('Или', style: TextStyle(fontWeight: FontWeight.w600)),
            if (picked == null)
              RadioGroup<bool>(
                groupValue: atMe,
                onChanged: (v) => set(() => atMe = v ?? false),
                child: Column(
                  children: [
                    RadioListTile<bool>(
                      value: true,
                      enabled: s.myPos != null,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Там, где я сейчас'),
                      subtitle: s.myPos == null
                          ? const Text('Включите передачу геолокации')
                          : null,
                    ),
                    const RadioListTile<bool>(
                      value: false,
                      contentPadding: EdgeInsets.zero,
                      title: Text('В центре карты'),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            PrimaryButton(
              label: 'Сохранить место',
              onPressed: () {
                if (name.text.trim().isEmpty) return;
                final at =
                    picked?.p ??
                    (atMe && s.myPos != null ? s.myPos! : s.mapCenter);
                s.addPlace(name.text, at, r);
                Navigator.pop(c);
                s.toast(
                  'Место «${name.text.trim()}» добавлено — семья получит уведомления о приходе и уходе',
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}
