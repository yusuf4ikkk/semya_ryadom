// =============================================================================
// family_tab.dart — раздел «Семья»: поиск по имени или номеру WhatsApp, список родных
// =============================================================================

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/models.dart';
import '../core/util.dart';
import '../state/app_state.dart';
import 'map_tab.dart' show batteryText, statusText;
import 'theme.dart';
import 'widgets.dart';

class FamilyTab extends StatefulWidget {
  const FamilyTab({super.key});

  @override
  State<FamilyTab> createState() => _FamilyTabState();
}

class _FamilyTabState extends State<FamilyTab> {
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
    final p = context.pal;
    final q = _q.text.trim();
    final all = s.members.values.toList()
      ..sort((a, b) => a.id == s.myId ? -1 : (b.id == s.myId ? 1 : a.name.compareTo(b.name)));
    final shown = all.where((m) => matches(m, q)).toList();
    final mine = s.members[s.myId];

    return ListView(
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 76, 16, MediaQuery.paddingOf(context).bottom + 110),
      children: [
        Glass(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
          child: Column(children: [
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
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(height: 6),
            if (all.length < 2 && q.isEmpty)
              _hint(p, 'Пока вы одни. Нажмите «Пригласить родных» и отправьте код.'),
            if (q.isNotEmpty && shown.isEmpty) _hint(p, 'Никого не найдено. Проверьте имя или номер.'),
            for (final m in shown) _row(context, s, m, mine),
          ]),
        ),
        const SizedBox(height: 14),
        PrimaryButton(
          icon: Icons.person_add_alt_1_outlined,
          label: 'Пригласить родных',
          onPressed: () => SharePlus.instance.share(ShareParams(text: s.inviteText())),
        ),
      ],
    );
  }

  Widget _hint(Palette p, String t) => Padding(padding: const EdgeInsets.all(14), child: Text(t, style: TextStyle(color: p.mute)));

  Widget _row(BuildContext context, AppState s, Member m, Member? mine) {
    final p = context.pal;
    final sel = m.id == s.selected;
    final fg = sel ? Colors.white : null;
    final sub = sel ? Colors.white70 : p.mute;
    double? d;
    if (m.active && mine != null && mine.active && m.id != s.myId) d = dist(mine.pos!, m.pos!);
    final near = d != null && d <= s.radius;
    final addr = s.addrText(m.id);
    final bat = batteryText(s, m);

    return Material(
      color: sel ? p.sel : (near ? Palette.near.withValues(alpha: .16) : Colors.transparent),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => s.openMember(m.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Avatar(id: m.id, name: m.name, live: m.active),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.id == s.myId ? '${m.name} (вы)' : m.name, style: TextStyle(fontWeight: FontWeight.w600, color: fg)),
                Text('${statusText(m)}${m.phone.isNotEmpty ? ' · ${fmtPhone(m.phone)}' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: sel ? sub : (m.active ? p.acc : p.mute))),
                if (addr != null)
                  Row(children: [
                    Icon(Icons.place_outlined, size: 14, color: sub),
                    const SizedBox(width: 3),
                    Expanded(child: Text(addr, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: fg ?? p.ink.withValues(alpha: .75)))),
                  ]),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (d != null) Text(fmtDist(d), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: sub)),
              if (bat != null)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(
                    (m.id == s.myId ? s.batCharging : m.chg) ? Icons.bolt : Icons.battery_std,
                    size: 16,
                    color: sel ? sub : ((m.id == s.myId ? s.batCharging : m.chg) ? Palette.ok : ((m.id == s.myId ? s.batLevel : m.bat)! < 20 ? Palette.danger : p.mute)),
                  ),
                  Text('${m.id == s.myId ? s.batLevel : m.bat}%', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: sub)),
                ]),
            ]),
          ]),
        ),
      ),
    );
  }
}
