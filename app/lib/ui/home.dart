// =============================================================================
// home.dart — главный экран: шапка, 4 раздела и нижняя панель-островок
// =============================================================================

import 'package:flutter/material.dart';

import '../core/config.dart';
import '../state/app_state.dart';
import 'always_on.dart';
import 'assistant_screen.dart';
import 'chats_tab.dart';
import 'family_tab.dart';
import 'map_tab.dart';
import 'profile_tab.dart';
import 'theme.dart';
import 'widgets.dart';

const _titles = ['Карта семьи', 'Чаты', 'Семья', 'Профиль и настройки'];

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    // Сообщения от логики показывает само приложение (main.dart) — на любом экране.
    // На экране ли приложение (для уведомлений и «прочитано»)
    _life = AppLifecycleListener(
      onStateChange: (st) {
        s.setForeground(st == AppLifecycleState.resumed);
      },
    );
    // Android: один раз предложить «Работать всегда» — чтобы уведомления и геолокация
    // приходили, даже когда приложение закрыто (после системного вопроса об уведомлениях)
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) offerAlwaysOn(context, once: true);
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    return Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      resizeToAvoidBottomInset: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: ClipRect(
          child: Frost(
            child: Container(
              decoration: BoxDecoration(
                color: p.glass,
                border: Border(bottom: BorderSide(color: p.line, width: .5)),
              ),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: 64,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(
                            'assets/icon.png',
                            width: 40,
                            height: 40,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Text(
                                appName,
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                _titles[s.tab],
                                style: TextStyle(fontSize: 13, color: p.mute),
                              ),
                            ],
                          ),
                        ),
                        // Помощник: «до работы», «где папа», вопросы к Claude
                        IconButton.filledTonal(
                          tooltip: 'Помощник',
                          style: IconButton.styleFrom(backgroundColor: p.soft2),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const AssistantScreen(),
                            ),
                          ),
                          icon: Icon(Icons.auto_awesome_rounded, color: p.acc),
                        ),
                        const SizedBox(width: 4),
                        // Связь: зелёная точка — на связи
                        Tooltip(
                          message: s.onlineCount > 0 ? 'на связи' : 'нет связи',
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: p.field,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: s.onlineCount > 0
                                    ? Palette.ok
                                    : Palette.danger,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Тема: солнце ↔ луна
                        IconButton.filledTonal(
                          tooltip: 'Сменить тему',
                          style: IconButton.styleFrom(backgroundColor: p.field),
                          onPressed: () => s.setTheme(
                            Theme.of(context).brightness == Brightness.dark
                                ? ThemeMode.light
                                : ThemeMode.dark,
                          ),
                          icon: Icon(
                            Theme.of(context).brightness == Brightness.dark
                                ? Icons.dark_mode_outlined
                                : Icons.light_mode_outlined,
                          ),
                        ),
                      ],
                    ),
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
          // IndexedStack хранит все разделы живыми: карта не «прыгает», чат не теряет прокрутку
          IndexedStack(
            index: s.tab,
            children: const [MapTab(), ChatsTab(), FamilyTab(), ProfileTab()],
          ),
        ],
      ),
      bottomNavigationBar: _Island(
        tab: s.tab,
        unread: s.unread,
        onTap: s.setTab,
      ),
    );
  }
}

/// Нижняя панель-островок, как в Telegram: «капля» переезжает под активную вкладку
class _Island extends StatelessWidget {
  const _Island({required this.tab, required this.unread, required this.onTap});

  final int tab, unread;
  final ValueChanged<int> onTap;

  static const _items = [
    (Icons.map_outlined, Icons.map, 'Карта'),
    (Icons.chat_bubble_outline, Icons.chat_bubble, 'Чат'),
    (Icons.people_outline, Icons.people, 'Семья'),
    (Icons.person_outline, Icons.person, 'Профиль'),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    // Пока открыта клавиатура — панель прячется, чтобы не занимать место
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .14),
                  blurRadius: 30,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Glass(
              radius: 30,
              strong: true,
              blur: true, // островок — настоящее стекло: под ним прокручивается содержимое
              padding: const EdgeInsets.all(6),
              child: LayoutBuilder(
                builder: (context, c) {
                  final w = c.maxWidth / 4;
                  return SizedBox(
                    height: 56,
                    child: Stack(
                      children: [
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 420),
                          curve: Curves.easeOutBack,
                          left: w * tab,
                          top: 0,
                          bottom: 0,
                          width: w,
                          child: Container(
                            decoration: BoxDecoration(
                              color: p.soft2,
                              borderRadius: BorderRadius.circular(24),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < 4; i++)
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(24),
                                  onTap: () => onTap(i),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Badge(
                                        isLabelVisible: i == 1 && unread > 0,
                                        label: Text(
                                          unread > 99 ? '99+' : '$unread',
                                        ),
                                        backgroundColor: Palette.danger,
                                        child: AnimatedScale(
                                          scale: i == tab ? 1.08 : 1,
                                          duration: const Duration(
                                            milliseconds: 300,
                                          ),
                                          child: Icon(
                                            i == tab
                                                ? _items[i].$2
                                                : _items[i].$1,
                                            color: i == tab ? p.acc : p.mute,
                                            size: 24,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _items[i].$3,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: i == tab ? p.acc : p.mute,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
