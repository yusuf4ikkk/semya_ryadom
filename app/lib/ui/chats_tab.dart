// =============================================================================
// chats_tab.dart — раздел «Чат»: список переписок, как в Telegram:
// «Семья», группы и личные чаты; новая группа, новый личный чат, игры
// =============================================================================

import 'package:flutter/material.dart';

import '../core/games.dart';
import '../core/keyring.dart';
import '../core/models.dart';
import '../core/util.dart';
import '../state/app_state.dart';
import 'conversation_screen.dart';
import 'games_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class ChatsTab extends StatefulWidget {
  const ChatsTab({super.key});

  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> with HiddenTabCache {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return cachedTab(1, s.tab, () => _build(context, s));
  }

  Widget _build(BuildContext context, AppState s) {
    final p = context.pal;
    final list = s.conversations;
    final myTurn = s.myGames.where((g) => g.turn == s.myId && !_over(g)).length;

    return Narrow(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          12,
          MediaQuery.paddingOf(context).top + 76,
          12,
          MediaQuery.paddingOf(context).bottom + 110,
        ),
        children: [
          // Быстрые действия
          Row(
            children: [
              Expanded(
                child: _Action(
                  icon: Icons.group_add_outlined,
                  label: 'Группа',
                  onTap: () => showNewGroup(context, s),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Action(
                  icon: Icons.person_add_alt_outlined,
                  label: 'Личный чат',
                  onTap: () => showNewDm(context, s),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Action(
                  icon: Icons.sports_esports_outlined,
                  label: 'Игры',
                  badge: myTurn,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const GamesScreen()),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Glass(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0) Divider(height: 1, indent: 76, color: p.line),
                  _ConvRow(
                    conv: list[i].conv,
                    last: list[i].last,
                    unread: list[i].unread,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_outline, size: 14, color: p.mute),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Личные чаты и группы зашифрованы своими ключами — их не прочитает никто, кроме участников.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: p.mute),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  bool _over(Game g) => g.moves.length >= (g.kind == 'ttt' ? 9 : 42);
}

/// Открыть переписку
void openConversation(BuildContext context, String conv) {
  final s = AppScope.read(context);
  s.openChat(conv);
  Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => ConversationScreen(conv: conv)))
      .then((_) => s.closeChat());
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = 0,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Glass(
      padding: EdgeInsets.zero,
      radius: 18,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: SizedBox(
          height: 64,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                isLabelVisible: badge > 0,
                label: Text('$badge'),
                backgroundColor: Palette.danger,
                child: Icon(icon, color: p.acc),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: p.acc,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Строка переписки: аватарка, название, последнее сообщение, время, непрочитанные
class _ConvRow extends StatelessWidget {
  const _ConvRow({
    required this.conv,
    required this.last,
    required this.unread,
  });
  final String conv;
  final ChatMsg? last;
  final int unread;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final title = s.convTitle(conv);
    final peer = s.dmPeer(conv);
    final typing = s.typingIn(conv);
    final isGroup = conv.startsWith('G');

    final avatar = conv == 'F'
        ? Avatar(id: 'FAMILY', name: 'С', size: 52, icon: Icons.home_rounded)
        : isGroup
        ? Avatar(id: conv, name: title, size: 52, icon: Icons.groups_rounded)
        : Avatar(
            id: peer ?? conv,
            name: title,
            size: 52,
            live: peer != null && (s.members[peer]?.active ?? false),
          );

    String preview;
    if (typing.isNotEmpty) {
      preview = '${typing.join(', ')} печатает…';
    } else if (last == null) {
      preview = conv == 'F' ? 'Чат всей семьи' : 'Нет сообщений';
    } else {
      final who = last!.from == s.myId
          ? 'Вы: '
          : (conv == 'F' || isGroup
                ? '${s.members[last!.from]?.name ?? last!.name}: '
                : '');
      preview =
          who +
          switch (last!.type) {
            'loc' => 'Местоположение',
            'sos' => 'SOS — нужна помощь!',
            'game' => 'Приглашение в игру',
            _ => last!.text,
          };
    }

    return InkWell(
      onTap: () => openConversation(context, conv),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            avatar,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isGroup) ...[
                        Icon(Icons.group, size: 15, color: p.mute),
                        const SizedBox(width: 3),
                      ],
                      if (peer != null) ...[
                        Icon(Icons.lock, size: 13, color: Palette.ok),
                        const SizedBox(width: 3),
                      ],
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      if (last != null) ...[
                        if (last!.from == s.myId) _Ticks(m: last!),
                        const SizedBox(width: 3),
                        Text(
                          _when(last!.ts),
                          style: TextStyle(fontSize: 12.5, color: p.mute),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            color: typing.isNotEmpty ? p.acc : p.mute,
                          ),
                        ),
                      ),
                      if (unread > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          constraints: const BoxConstraints(minWidth: 22),
                          decoration: BoxDecoration(
                            color: p.acc,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            unread > 99 ? '99+' : '$unread',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _when(int ts) {
    final d = DateTime.fromMillisecondsSinceEpoch(ts), t = DateTime.now();
    if (d.year == t.year && d.month == t.month && d.day == t.day) {
      return hhmm(ts);
    }
    return dayLabel(ts) == 'Вчера' ? 'вчера' : '${d.day}.${two(d.month)}';
  }
}

/// Галочки у своего сообщения: часы — не ушло, одна — отправлено, две синие — прочитано
class _Ticks extends StatelessWidget {
  const _Ticks({required this.m});
  final ChatMsg m;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    if (m.pending) return Icon(Icons.schedule, size: 15, color: p.mute);
    return s.isRead(m)
        ? Icon(Icons.done_all, size: 17, color: p.acc)
        : Icon(Icons.done, size: 16, color: p.mute);
  }
}

/* ---------- Новая группа и новый личный чат ---------- */

/// Выбор участников семьи
Future<List<String>?> pickMembers(
  BuildContext context,
  AppState s, {
  required String title,
  bool multi = true,
  Set<String> exclude = const {},
}) {
  final chosen = <String>{};
  final list = s.reachable.where((m) => !exclude.contains(m.id)).toList();
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'Пока некого позвать: родные должны открыть новую версию приложения — тогда здесь появятся их имена.',
                  style: TextStyle(color: c.pal.mute),
                ),
              ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(c).height * .5,
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final m in list)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Avatar(id: m.id, name: m.name, size: 42),
                      title: Text(m.name),
                      trailing: multi
                          ? Checkbox(
                              value: chosen.contains(m.id),
                              onChanged: (_) => set(
                                () => chosen.contains(m.id)
                                    ? chosen.remove(m.id)
                                    : chosen.add(m.id),
                              ),
                            )
                          : const Icon(Icons.chevron_right),
                      onTap: multi
                          ? () => set(
                              () => chosen.contains(m.id)
                                  ? chosen.remove(m.id)
                                  : chosen.add(m.id),
                            )
                          : () => Navigator.pop(c, [m.id]),
                    ),
                ],
              ),
            ),
            if (multi) ...[
              const SizedBox(height: 10),
              PrimaryButton(
                label: 'Готово (${chosen.length})',
                onPressed: chosen.isEmpty
                    ? null
                    : () => Navigator.pop(c, chosen.toList()),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

Future<void> showNewDm(BuildContext context, AppState s) async {
  final ids = await pickMembers(
    context,
    s,
    title: 'Личный чат с…',
    multi: false,
  );
  if (ids == null || ids.isEmpty || !context.mounted) return;
  openConversation(context, Keyring.dmConv(s.myId, ids.first));
}

Future<void> showNewGroup(BuildContext context, AppState s) async {
  final name = TextEditingController();
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(c).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Новая группа',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: name,
            autofocus: true,
            maxLength: 32,
            decoration: const InputDecoration(
              hintText: 'Название, например «Родители»',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          PrimaryButton(
            label: 'Выбрать участников',
            onPressed: () => Navigator.pop(c, true),
          ),
        ],
      ),
    ),
  );
  if (ok != true || name.text.trim().isEmpty || !context.mounted) return;
  final ids = await pickMembers(
    context,
    s,
    title: 'Участники «${name.text.trim()}»',
  );
  if (ids == null || ids.isEmpty || !context.mounted) return;
  final conv = await s.createGroup(name.text, ids);
  if (conv != null && context.mounted) openConversation(context, conv);
}
