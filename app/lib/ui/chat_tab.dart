// =============================================================================
// chat_tab.dart — раздел «Чат»: переписка семьи, быстрые фразы, место, SOS
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/config.dart';
import '../core/models.dart';
import '../core/util.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

class ChatTab extends StatefulWidget {
  const ChatTab({super.key});

  @override
  State<ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<ChatTab>
    with AutomaticKeepAliveClientMixin, HiddenTabCache {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _count = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send(AppState s) {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    s.sendChat('text', t);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = AppScope.of(context);
    return cachedTab(1, s.tab, () => _build(context, s));
  }

  Widget _build(BuildContext context, AppState s) {
    final p = context.pal;
    final msgs = s.chatSorted;

    // Пришло новое — список перевёрнут, так что «низ» — это начало; держимся у новых
    if (msgs.length != _count) {
      _count = msgs.length;
      if (s.tab == 1) {
        WidgetsBinding.instance.addPostFrameCallback((_) => s.markRead());
      }
    }

    // Лента строится снизу вверх (reverse): новые сообщения всегда у поля ввода.
    // Здесь — только лёгкий список «что показать»; сами пузыри создаются лениво,
    // когда попадают на экран (ListView.builder), — даже 300 сообщений не тормозят.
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

    return Column(
      children: [
        SizedBox(height: MediaQuery.paddingOf(context).top + 64),
        Expanded(
          child: msgs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.chat_bubble_outline, size: 54, color: p.acc),
                        const SizedBox(height: 8),
                        const Text(
                          'Здесь пока тихо',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Напишите семье первое сообщение или нажмите быструю фразу ниже.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.mute),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  itemCount: items.length + 1,
                  itemBuilder: (_, i) {
                    if (i < items.length) {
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
                                ),
                              ),
                      );
                    }
                    return Center(
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: p.bubble,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.lock_outline, size: 14, color: p.mute),
                            const SizedBox(width: 6),
                            Text(
                              'Сообщения видят только члены семьи. Хранятся 7 дней.',
                              style: TextStyle(fontSize: 12.5, color: p.mute),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        // Поле ввода с быстрыми фразами
        Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            4,
            12,
            MediaQuery.viewInsetsOf(context).bottom > 0
                ? 8
                : MediaQuery.paddingOf(context).bottom + 92,
          ),
          child: Narrow(
            child: Glass(
              radius: 26,
              blur: true, // под полем ввода прокручиваются сообщения
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Быстрые фразы — горизонтальная лента «таблеток»
                  SizedBox(
                    height: 34,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final q in quickPhrases)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Material(
                              color: p.soft,
                              shape: const StadiumBorder(),
                              child: InkWell(
                                customBorder: const StadiumBorder(),
                                onTap: () => s.sendChat('text', q),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Center(
                                    child: Text(
                                      q,
                                      style: TextStyle(
                                        color: p.acc,
                                        fontWeight: FontWeight.w600,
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
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _Circle(
                        icon: Icons.near_me_outlined,
                        color: p.ink,
                        bg: p.field,
                        tip: 'Отправить моё местоположение',
                        onTap: s.sendLocation,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _input,
                          minLines: 1,
                          maxLines: 5,
                          maxLength: chatMax,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(s),
                          decoration: InputDecoration(
                            hintText: 'Сообщение',
                            counterText: '',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(21),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _Circle(
                        icon: Icons.warning_amber_rounded,
                        color: Palette.danger,
                        bg: Palette.danger.withValues(alpha: .12),
                        tip: 'SOS',
                        onTap: () async {
                          if (await confirm(
                            context,
                            'Отправить SOS всей семье? Родные получат тревогу и ваше местоположение.',
                            'Отправить SOS',
                          )) {
                            s.sendSOS();
                          }
                        },
                      ),
                      const SizedBox(width: 6),
                      _Circle(
                        icon: Icons.send_rounded,
                        color: Colors.white,
                        gradient: p.gradient,
                        tip: 'Отправить',
                        onTap: () => _send(s),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({
    required this.icon,
    required this.color,
    this.bg,
    this.gradient,
    required this.tip,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final Color? bg;
  final Gradient? gradient;
  final String tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: bg,
          gradient: gradient,
        ),
        child: Icon(icon, color: color, size: 21),
      ),
    ),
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
        color: context.pal.bubble,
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
  });
  final ChatMsg m;
  final bool first, last;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final mine = m.from == s.myId;
    final sos = m.type == 'sos';
    final who = s.members[m.from]?.name ?? m.name;
    final fg = mine || sos ? Colors.white : p.ink;
    final r = const Radius.circular(18), tail = const Radius.circular(6);

    final time = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          hhmm(m.ts),
          style: TextStyle(fontSize: 11.5, color: fg.withValues(alpha: .7)),
        ),
        if (mine) ...[
          const SizedBox(width: 3),
          Icon(
            m.pending ? Icons.schedule : Icons.done,
            size: 15,
            color: fg.withValues(alpha: .8),
          ),
        ],
      ],
    );

    Widget body;
    if (m.type == 'text') {
      body = Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 10,
        children: [
          Text(m.text, style: TextStyle(color: fg, fontSize: 15.5)),
          Padding(padding: const EdgeInsets.only(top: 4), child: time),
        ],
      );
    } else {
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
                      style: TextStyle(color: fg, fontWeight: FontWeight.w700),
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
                  onPressed: () => s.showOnMap(m),
                  icon: const Icon(Icons.map_outlined, size: 18),
                  label: const Text('На карте'),
                ),
              const SizedBox(width: 10),
              time,
            ],
          ),
        ],
      );
    }

    final bubble = Container(
      constraints: BoxConstraints(
        maxWidth: (MediaQuery.sizeOf(context).width.clamp(0, 720)) * .76,
      ),
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 6),
      decoration: BoxDecoration(
        color: sos ? null : (mine ? null : p.bubble),
        gradient: sos
            ? const LinearGradient(colors: [Color(0xFFFF7A7A), Palette.danger])
            : (mine ? p.gradient : null),
        borderRadius: BorderRadius.only(
          topLeft: r,
          topRight: r,
          bottomLeft: !mine && last ? tail : r,
          bottomRight: mine && last ? tail : r,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!mine && first)
            Text(
              who,
              style: TextStyle(
                color: sos ? Colors.white : avatarColors[colorIdx(m.from)][1],
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          body,
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine)
            SizedBox(
              width: 42,
              child: last
                  ? GestureDetector(
                      onTap: () => s.openMember(m.from),
                      child: Avatar(id: m.from, name: who, size: 34),
                    )
                  : null,
            ),
          GestureDetector(
            // Долгое нажатие на своё сообщение — удалить у всех
            onLongPress: mine
                ? () async {
                    HapticFeedback.mediumImpact();
                    if (await confirm(
                      context,
                      'Удалить это сообщение у всех?',
                      'Удалить',
                    )) {
                      s.deleteMsg(m.id);
                    }
                  }
                : null,
            child: bubble,
          ),
        ],
      ),
    );
  }
}
