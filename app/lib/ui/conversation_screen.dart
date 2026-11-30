// =============================================================================
// conversation_screen.dart — переписка: сообщения, ответы, реакции,
// «прочитано» (две синие галочки), «печатает…», голосовой ввод,
// место, SOS и приглашения в игру. Поле ввода — внизу экрана.
// =============================================================================

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/config.dart';
import '../services/device.dart' show openExternal;
import '../core/games.dart';
import '../core/models.dart';
import '../core/util.dart';
import '../state/app_state.dart';
import 'chats_tab.dart' show pickMembers;
import 'games_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Реакции — иконками
const reactions = <String, IconData>{
  'like': Icons.thumb_up_rounded,
  'love': Icons.favorite_rounded,
  'haha': Icons.sentiment_very_satisfied_rounded,
  'wow': Icons.auto_awesome_rounded,
  'sad': Icons.sentiment_dissatisfied_rounded,
};
const _reactColors = <String, Color>{
  'like': Color(0xFF3390EC),
  'love': Color(0xFFFF3B30),
  'haha': Color(0xFFFF9500),
  'wow': Color(0xFFAF52DE),
  'sad': Color(0xFF8E8E93),
};

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.conv});
  final String conv;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _input = TextEditingController();
  ChatMsg? _replyTo;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send(AppState s) {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    s.sendChat(widget.conv, 'text', t, re: _replyTo?.id);
    _input.clear();
    setState(() => _replyTo = null);
  }

  // Меню сообщения: реакции, ответить, копировать, удалить
  Future<void> _menu(AppState s, ChatMsg m) async {
    HapticFeedback.selectionClick();
    final p = context.pal;
    await showModalBottomSheet(
      context: context,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final e in reactions.entries)
                  IconButton.filledTonal(
                    iconSize: 28,
                    style: IconButton.styleFrom(backgroundColor: p.field),
                    onPressed: () {
                      Navigator.pop(c);
                      s.react(m, e.key);
                    },
                    icon: Icon(e.value, color: _reactColors[e.key]),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: const Text('Ответить'),
              onTap: () {
                Navigator.pop(c);
                setState(() => _replyTo = m);
              },
            ),
            if (m.type == 'text')
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Копировать'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: m.text));
                  Navigator.pop(c);
                  s.toast('Скопировано');
                },
              ),
            if (m.from == s.myId)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Palette.danger,
                ),
                title: const Text(
                  'Удалить у всех',
                  style: TextStyle(color: Palette.danger),
                ),
                onTap: () {
                  Navigator.pop(c);
                  s.deleteMsg(m);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _game(AppState s) async {
    final peer = s.dmPeer(widget.conv);
    final opponent =
        peer ??
        (await pickMembers(
          context,
          s,
          title: 'С кем сыграть?',
          multi: false,
        ))?.firstOrNull;
    if (opponent == null || !mounted) return;
    final kind = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Во что сыграем?',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            for (final k in ['ttt', 'c4'])
              ListTile(
                leading: Icon(
                  k == 'ttt'
                      ? Icons.grid_3x3_rounded
                      : Icons.view_column_rounded,
                  color: c.pal.acc,
                ),
                title: Text(gameName(k)),
                subtitle: Text(
                  k == 'ttt'
                      ? 'Поле 3×3 — кто первым выстроит три в ряд'
                      : 'Бросайте фишки — кто первым соберёт четыре в линию',
                ),
                onTap: () => Navigator.pop(c, k),
              ),
          ],
        ),
      ),
    );
    if (kind == null) return;
    await s.newGame(kind, opponent, widget.conv);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final conv = widget.conv;
    final msgs = s.messagesOf(conv);
    final peer = s.dmPeer(conv);
    final group = conv.startsWith('G') ? s.groups[conv.substring(1)] : null;
    final typing = s.typingIn(conv);
    final title = s.convTitle(conv);

    final subtitle = typing.isNotEmpty
        ? '${typing.join(', ')} печатает…'
        : conv == 'F'
        ? '${s.members.length} в семье'
        : group != null
        ? '${group.members.length} участников · зашифровано'
        : (peer != null && (s.members[peer]?.active ?? false)
              ? 'в сети · лично, зашифровано'
              : 'лично, зашифровано');

    // Список: снизу вверх; пузыри создаются лениво
    final days = [for (final m in msgs) dayLabel(m.ts)];
    final items = <({ChatMsg? m, String? day, bool first, bool last})>[];
    for (var i = msgs.length - 1; i >= 0; i--) {
      final m = msgs[i];
      final first =
          i == 0 || msgs[i - 1].from != m.from || days[i - 1] != days[i];
      final last =
          i == msgs.length - 1 ||
          msgs[i + 1].from != m.from ||
          days[i + 1] != days[i];
      items.add((m: m, day: null, first: first, last: last));
      if (i == 0 || days[i - 1] != days[i]) {
        items.add((m: null, day: days[i], first: false, last: false));
      }
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              decoration: BoxDecoration(
                color: p.glass,
                border: Border(bottom: BorderSide(color: p.line, width: .5)),
              ),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: 60,
                  child: Row(
                    children: [
                      const BackButton(),
                      conv == 'F'
                          ? const Avatar(
                              id: 'FAMILY',
                              name: 'С',
                              size: 40,
                              icon: Icons.home_rounded,
                            )
                          : group != null
                          ? Avatar(
                              id: conv,
                              name: title,
                              size: 40,
                              icon: Icons.groups_rounded,
                            )
                          : Avatar(id: peer ?? conv, name: title, size: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: typing.isNotEmpty ? p.acc : p.mute,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Сыграть',
                        onPressed: () => _game(s),
                        icon: Icon(Icons.sports_esports_outlined, color: p.acc),
                      ),
                      if (peer != null &&
                          (s.members[peer]?.phone ?? '').isNotEmpty)
                        IconButton(
                          tooltip: 'Позвонить',
                          onPressed: () => _call(s, peer),
                          icon: Icon(Icons.call_outlined, color: p.acc),
                        ),
                      if (group != null)
                        PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'add') {
                              final ids = await pickMembers(
                                context,
                                s,
                                title: 'Добавить в «${group.name}»',
                                exclude: group.members.toSet(),
                              );
                              if (ids != null && ids.isNotEmpty) {
                                s.addToGroup(group.id, ids);
                              }
                            } else if (v == 'leave' &&
                                await confirm(
                                  context,
                                  'Выйти из группы «${group.name}»?',
                                  'Выйти',
                                )) {
                              await s.leaveGroup(group.id);
                              if (context.mounted) Navigator.pop(context);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'add',
                              child: Text('Добавить участников'),
                            ),
                            const PopupMenuItem(
                              value: 'leave',
                              child: Text(
                                'Выйти из группы',
                                style: TextStyle(color: Palette.danger),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          const Backdrop(),
          Column(
            children: [
              Expanded(
                child: msgs.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                peer != null || group != null
                                    ? Icons.lock_outline
                                    : Icons.chat_bubble_outline,
                                size: 54,
                                color: p.acc,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                peer != null || group != null
                                    ? 'Переписка зашифрована'
                                    : 'Здесь пока тихо',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                peer != null || group != null
                                    ? 'Сообщения увидят только участники этого чата.'
                                    : 'Напишите первое сообщение или нажмите быструю фразу ниже.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: p.mute),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: EdgeInsets.fromLTRB(
                          10,
                          8,
                          10,
                          MediaQuery.paddingOf(context).top + 70,
                        ),
                        itemCount: items.length,
                        itemBuilder: (_, i) {
                          final it = items[i];
                          return Narrow(
                            child: it.m == null
                                ? _DaySep(it.day!)
                                : RepaintBoundary(
                                    child: _Bubble(
                                      key: ValueKey(it.m!.id),
                                      m: it.m!,
                                      first: it.first,
                                      last: it.last,
                                      showName: conv == 'F' || group != null,
                                      onMenu: () => _menu(s, it.m!),
                                      onReply: () =>
                                          setState(() => _replyTo = it.m),
                                    ),
                                  ),
                          );
                        },
                      ),
              ),
              if (!s.canWrite(conv))
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  color: Palette.near.withValues(alpha: .15),
                  child: Text(
                    conv.startsWith('D')
                        ? 'Собеседник ещё не обновил приложение — написать лично можно будет, когда он откроет новую версию.'
                        : 'Получаем ключ группы…',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
              _Composer(
                controller: _input,
                replyTo: _replyTo,
                onCancelReply: () => setState(() => _replyTo = null),
                onSend: () => _send(s),
                onTyping: () => s.sendTyping(conv),
                onQuick: (q) => s.sendChat(conv, 'text', q),
                onLocation: () => s.sendLocation(conv),
                onSos: conv == 'F'
                    ? () async {
                        if (await confirm(
                          context,
                          'Отправить SOS всей семье? Родные получат тревогу и ваше местоположение.',
                          'Отправить SOS',
                        )) {
                          s.sendSOS();
                        }
                      }
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _call(AppState s, String id) {
    final phone = s.members[id]?.phone ?? '';
    if (phone.isNotEmpty) openExternal('tel:+$phone');
  }
}

/// Поле ввода внизу: ответ, быстрые фразы, место, голос, отправка
class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.replyTo,
    required this.onCancelReply,
    required this.onSend,
    required this.onTyping,
    required this.onQuick,
    required this.onLocation,
    this.onSos,
  });

  final TextEditingController controller;
  final ChatMsg? replyTo;
  final VoidCallback onCancelReply, onSend, onTyping, onLocation;
  final ValueChanged<String> onQuick;
  final VoidCallback? onSos;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  void _onText() {
    final has = widget.controller.text.trim().isNotEmpty;
    if (has) widget.onTyping();
    if (has != _hasText) setState(() => _hasText = has);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = AppScope.of(context);
    final r = widget.replyTo;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Container(
          decoration: BoxDecoration(
            color: p.glass,
            border: Border(top: BorderSide(color: p.line, width: .5)),
          ),
          padding: EdgeInsets.fromLTRB(
            8,
            6,
            8,
            6 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Narrow(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Ответ на сообщение
                if (r != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                    padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                    decoration: BoxDecoration(
                      border: Border(left: BorderSide(color: p.acc, width: 3)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.reply_rounded, color: p.acc, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.from == s.myId
                                    ? 'Вы'
                                    : (s.members[r.from]?.name ?? r.name),
                                style: TextStyle(
                                  color: p.acc,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                _previewOf(r),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.mute, fontSize: 13.5),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onCancelReply,
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                  ),
                // Быстрые фразы — «таблетки» с обводкой
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final q in quickPhrases)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Material(
                            color: Colors.transparent,
                            shape: StadiumBorder(
                              side: BorderSide(
                                color: p.acc.withValues(alpha: .45),
                                width: 1,
                              ),
                            ),
                            child: InkWell(
                              customBorder: const StadiumBorder(),
                              onTap: () => widget.onQuick(q),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                ),
                                child: Center(
                                  child: Text(
                                    q,
                                    style: TextStyle(
                                      color: p.acc,
                                      fontWeight: FontWeight.w500,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _Round(
                      icon: Icons.near_me_outlined,
                      color: p.mute,
                      tip: 'Отправить моё местоположение',
                      onTap: widget.onLocation,
                    ),
                    if (widget.onSos != null)
                      _Round(
                        icon: Icons.warning_amber_rounded,
                        color: Palette.danger,
                        tip: 'SOS',
                        onTap: widget.onSos!,
                      ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: TextField(
                        controller: widget.controller,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: chatMax,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => widget.onSend(),
                        decoration: InputDecoration(
                          hintText: 'Сообщение',
                          counterText: '',
                          isDense: true,
                          filled: true,
                          fillColor:
                              Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF1C1C1E)
                              : Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(21),
                            borderSide: BorderSide(color: p.line, width: 1),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(21),
                            borderSide: BorderSide(color: p.acc, width: 1.2),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      transitionBuilder: (c, a) =>
                          ScaleTransition(scale: a, child: c),
                      child: _hasText
                          ? InkWell(
                              key: const ValueKey('send'),
                              customBorder: const CircleBorder(),
                              onTap: widget.onSend,
                              child: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: p.acc,
                                ),
                                child: const Icon(
                                  Icons.arrow_upward_rounded,
                                  color: Colors.white,
                                ),
                              ),
                            )
                          : MicButton(
                              key: const ValueKey('mic'),
                              controller: widget.controller,
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _previewOf(ChatMsg m) => switch (m.type) {
  'loc' => 'Местоположение',
  'sos' => 'SOS — нужна помощь!',
  'game' => 'Приглашение в игру',
  _ => m.text,
};

class _Round extends StatelessWidget {
  const _Round({
    required this.icon,
    required this.color,
    required this.tip,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final String tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tip,
    onPressed: onTap,
    icon: Icon(icon, color: color),
    constraints: const BoxConstraints.tightFor(width: 40, height: 42),
  );
}

class _DaySep extends StatelessWidget {
  const _DaySep(this.day);
  final String day;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: context.pal.field,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        day,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
    ),
  );
}

/// Пузырь сообщения
class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.m,
    required this.first,
    required this.last,
    required this.showName,
    required this.onMenu,
    required this.onReply,
  });
  final ChatMsg m;
  final bool first, last, showName;
  final VoidCallback onMenu, onReply;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final mine = m.from == s.myId;
    final sos = m.type == 'sos';
    final who = s.members[m.from]?.name ?? m.name;
    final fg = mine || sos ? Colors.white : p.ink;
    const r = Radius.circular(18), tail = Radius.circular(5);
    final bg = sos ? Palette.danger : (mine ? p.mine : p.bubble);
    final reply = s.msgById(m.conv, m.re);
    final reacts = s.reactionsOf(m.conv, m.id);

    final time = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          hhmm(m.ts),
          style: TextStyle(fontSize: 11.5, color: fg.withValues(alpha: .7)),
        ),
        if (mine) ...[
          const SizedBox(width: 3),
          m.pending
              ? Icon(Icons.schedule, size: 14, color: fg.withValues(alpha: .8))
              : s.isRead(m)
              ? Icon(
                  Icons.done_all,
                  size: 16,
                  color: sos ? Colors.white : p.read,
                ) // две синие — прочитано
              : Icon(
                  Icons.done,
                  size: 15,
                  color: fg.withValues(alpha: .8),
                ), // одна — отправлено
        ],
      ],
    );

    Widget body;
    switch (m.type) {
      case 'game':
        final g = m.game == null ? null : s.games[m.game!];
        body = _GameCard(m: m, g: g, mine: mine, time: time);
      case 'loc' || 'sos':
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: mine || sos ? Colors.white24 : p.soft2,
                  child: Icon(
                    sos ? Icons.warning_amber_rounded : Icons.place_outlined,
                    color: mine || sos ? Colors.white : p.acc,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sos ? 'SOS — нужна помощь!' : 'Местоположение',
                        style: TextStyle(
                          color: fg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        m.hasPos
                            ? (sos
                                  ? 'Место отправлено'
                                  : '${m.lat!.toStringAsFixed(5)}, ${m.lng!.toStringAsFixed(5)}')
                            : 'Место неизвестно',
                        style: TextStyle(
                          color: fg.withValues(alpha: .75),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (m.hasPos)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: mine || sos ? Colors.white24 : p.soft,
                      foregroundColor: mine || sos ? Colors.white : p.acc,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      Navigator.of(context).popUntil((r) => r.isFirst);
                      s.showOnMap(m);
                    },
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('На карте'),
                  ),
                const SizedBox(width: 10),
                time,
              ],
            ),
          ],
        );
      default:
        body = Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 10,
          children: [
            Text(m.text, style: TextStyle(color: fg, fontSize: 15.5)),
            Padding(padding: const EdgeInsets.only(top: 4), child: time),
          ],
        );
    }

    final bubble = Container(
      constraints: BoxConstraints(
        maxWidth: (MediaQuery.sizeOf(context).width.clamp(0, 720)) * .78,
      ),
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.only(
          topLeft: r,
          topRight: r,
          bottomLeft: !mine && last ? tail : r,
          bottomRight: mine && last ? tail : r,
        ),
        boxShadow: mine || sos
            ? null
            : [
                BoxShadow(
                  color: p.glassShadow,
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!mine && first && showName)
            Text(
              who,
              style: TextStyle(
                color: sos ? Colors.white : avatarColors[colorIdx(m.from)][1],
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          // Цитата сообщения, на которое ответили
          if (reply != null)
            Container(
              margin: const EdgeInsets.only(top: 2, bottom: 4),
              padding: const EdgeInsets.fromLTRB(8, 3, 8, 3),
              decoration: BoxDecoration(
                color: (mine || sos ? Colors.white : p.acc).withValues(
                  alpha: .14,
                ),
                borderRadius: BorderRadius.circular(6),
                border: Border(
                  left: BorderSide(
                    color: mine || sos ? Colors.white : p.acc,
                    width: 3,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reply.from == s.myId
                        ? 'Вы'
                        : (s.members[reply.from]?.name ?? reply.name),
                    style: TextStyle(
                      color: mine || sos ? Colors.white : p.acc,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                  Text(
                    _previewOf(reply),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg.withValues(alpha: .85),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          body,
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.only(top: first ? 6 : 2),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine && showName)
            SizedBox(
              width: 40,
              child: last
                  ? GestureDetector(
                      onTap: () {
                        Navigator.of(context).popUntil((r) => r.isFirst);
                        s.openMember(m.from);
                      },
                      child: Avatar(id: m.from, name: who, size: 32),
                    )
                  : null,
            ),
          Flexible(
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onLongPress: onMenu,
                  onDoubleTap: () =>
                      s.react(m, 'love'), // двойное касание — «сердечко»
                  onHorizontalDragEnd: (d) {
                    if ((d.primaryVelocity ?? 0).abs() > 300) {
                      onReply(); // смахнуть — ответить
                    }
                  },
                  child: bubble,
                ),
                if (reacts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Wrap(
                      spacing: 4,
                      children: [
                        for (final e in reacts.entries)
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: () => s.react(m, e.key),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: e.value.contains(s.myId)
                                    ? p.soft2
                                    : p.field,
                                borderRadius: BorderRadius.circular(99),
                                border: e.value.contains(s.myId)
                                    ? Border.all(
                                        color: p.acc.withValues(alpha: .5),
                                      )
                                    : null,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    reactions[e.key] ?? Icons.favorite,
                                    size: 15,
                                    color: _reactColors[e.key],
                                  ),
                                  if (e.value.length > 1) ...[
                                    const SizedBox(width: 3),
                                    Text(
                                      '${e.value.length}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Карточка приглашения в игру
class _GameCard extends StatelessWidget {
  const _GameCard({
    required this.m,
    required this.g,
    required this.mine,
    required this.time,
  });
  final ChatMsg m;
  final Game? g;
  final bool mine;
  final Widget time;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final fg = mine ? Colors.white : context.pal.ink;
    final game = g;
    String status;
    if (game == null) {
      status = 'Загрузка…';
    } else {
      final r = game.result;
      status = r.over
          ? (r.winner == null
                ? 'Ничья'
                : (r.winner == s.myId
                      ? 'Вы победили!'
                      : '${s.members[r.winner!]?.name ?? 'Соперник'} победил(а)'))
          : (game.turn == s.myId
                ? 'Ваш ход'
                : 'Ход: ${s.members[game.turn]?.name ?? 'соперник'}');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: mine ? Colors.white24 : context.pal.soft2,
              child: Icon(
                game?.kind == 'c4'
                    ? Icons.view_column_rounded
                    : Icons.grid_3x3_rounded,
                color: mine ? Colors.white : context.pal.acc,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    game == null ? 'Игра' : gameName(game.kind),
                    style: TextStyle(color: fg, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    status,
                    style: TextStyle(
                      color: fg.withValues(alpha: .8),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (game != null)
              TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: mine ? Colors.white24 : context.pal.soft,
                  foregroundColor: mine ? Colors.white : context.pal.acc,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => GameBoardScreen(gameId: game.id),
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: const Text('Играть'),
              ),
            const SizedBox(width: 10),
            time,
          ],
        ),
      ],
    );
  }
}
