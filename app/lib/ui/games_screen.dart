// =============================================================================
// games_screen.dart — игры онлайн с родными: «Крестики-нолики» и «4 в ряд».
// Список партий и игровое поле с анимацией; ходы приходят через семью.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/games.dart';
import '../core/keyring.dart';
import '../core/models.dart';
import '../state/app_state.dart';
import 'chats_tab.dart' show pickMembers;
import 'theme.dart';
import 'widgets.dart';

/// Список моих партий + новая игра
class GamesScreen extends StatelessWidget {
  const GamesScreen({super.key});

  Future<void> _new(BuildContext context, AppState s, String kind) async {
    final ids = await pickMembers(
      context,
      s,
      title: '${gameName(kind)}: с кем?',
      multi: false,
    );
    if (ids == null || ids.isEmpty) return;
    final conv = Keyring.dmConv(s.myId, ids.first);
    await s.newGame(kind, ids.first, s.canWrite(conv) ? conv : 'F');
    final g = s.myGames.firstOrNull;
    if (g != null && context.mounted) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => GameBoardScreen(gameId: g.id)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final games = s.myGames;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Игры'),
        backgroundColor: p.bg,
        surfaceTintColor: Colors.transparent,
      ),
      body: Narrow(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: _NewGameCard(
                    kind: 'ttt',
                    onTap: () => _new(context, s, 'ttt'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _NewGameCard(
                    kind: 'c4',
                    onTap: () => _new(context, s, 'c4'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (games.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  'Партии',
                  style: TextStyle(color: p.mute, fontWeight: FontWeight.w600),
                ),
              ),
            if (games.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Выберите игру и соперника — ему придёт приглашение в чат.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.mute),
                ),
              ),
            for (final g in games) _GameRow(g: g),
          ],
        ),
      ),
    );
  }
}

class _NewGameCard extends StatelessWidget {
  const _NewGameCard({required this.kind, required this.onTap});
  final String kind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Material(
      color: kind == 'ttt' ? p.acc : const Color(0xFFFF9500),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                kind == 'ttt'
                    ? Icons.grid_3x3_rounded
                    : Icons.view_column_rounded,
                color: Colors.white,
                size: 34,
              ),
              const SizedBox(height: 18),
              Text(
                gameName(kind),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Text('Новая игра', style: TextStyle(color: Colors.white70)),
            ],
          ),
        ),
      ),
    );
  }
}

class _GameRow extends StatelessWidget {
  const _GameRow({required this.g});
  final Game g;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final other = g.x == s.myId ? g.o : g.x;
    final r = g.result;
    final status = r.over
        ? (r.winner == null
              ? 'Ничья'
              : (r.winner == s.myId ? 'Победа' : 'Поражение'))
        : (g.turn == s.myId ? 'Ваш ход' : 'Ждём хода соперника');
    final hot = !r.over && g.turn == s.myId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Glass(
        padding: EdgeInsets.zero,
        radius: 18,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 4,
          ),
          leading: Avatar(
            id: other,
            name: s.members[other]?.name ?? '?',
            size: 44,
          ),
          title: Text(
            '${gameName(g.kind)} · ${s.members[other]?.name ?? 'соперник'}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            status,
            style: TextStyle(
              color: hot ? p.acc : p.mute,
              fontWeight: hot ? FontWeight.w600 : null,
            ),
          ),
          trailing: Icon(Icons.chevron_right, color: p.mute),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => GameBoardScreen(gameId: g.id)),
          ),
        ),
      ),
    );
  }
}

/// Игровое поле
class GameBoardScreen extends StatelessWidget {
  const GameBoardScreen({super.key, required this.gameId});
  final String gameId;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final g = s.games[gameId];
    if (g == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final r = g.result;
    final me = s.myId;
    final playing = g.x == me || g.o == me;
    String name(String id) =>
        id == me ? 'Вы' : (s.members[id]?.name ?? 'Соперник');

    final status = r.over
        ? (r.winner == null
              ? 'Ничья!'
              : (r.winner == me
                    ? 'Вы победили!'
                    : '${name(r.winner!)} победил(а)'))
        : (g.turn == me ? 'Ваш ход' : 'Ход: ${name(g.turn)}');

    return Scaffold(
      appBar: AppBar(
        title: Text(gameName(g.kind)),
        backgroundColor: p.bg,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        child: Narrow(
          max: 520,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Игроки
                Row(
                  children: [
                    Expanded(
                      child: _Player(
                        id: g.x,
                        name: name(g.x),
                        mark: _Mark.x,
                        kind: g.kind,
                        active: !r.over && g.turn == g.x,
                      ),
                    ),
                    Text(
                      'vs',
                      style: TextStyle(
                        color: p.mute,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Expanded(
                      child: _Player(
                        id: g.o,
                        name: name(g.o),
                        mark: _Mark.o,
                        kind: g.kind,
                        active: !r.over && g.turn == g.o,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    status,
                    key: ValueKey(status),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: r.over && r.winner == me
                          ? Palette.ok
                          : (g.turn == me && !r.over ? p.acc : p.ink),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: Center(
                    child: g.kind == 'ttt'
                        ? _TttBoard(
                            g: g,
                            canPlay: playing && !r.over && g.turn == me,
                            onMove: (i) => _move(s, g, i),
                          )
                        : _C4Board(
                            g: g,
                            canPlay: playing && !r.over && g.turn == me,
                            onMove: (c) => _move(s, g, c),
                          ),
                  ),
                ),
                if (r.over && playing)
                  PrimaryButton(
                    icon: Icons.replay_rounded,
                    label: 'Сыграть ещё',
                    onPressed: () async {
                      await s.rematch(g.id);
                      final ng = s.myGames.firstOrNull;
                      if (ng != null && context.mounted) {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            builder: (_) => GameBoardScreen(gameId: ng.id),
                          ),
                        );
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

  void _move(AppState s, Game g, int m) {
    HapticFeedback.lightImpact();
    s.move(g.id, m);
  }
}

enum _Mark { x, o }

const _xColor = Color(0xFF3390EC);
const _oColor = Color(0xFFFF9500);

class _Player extends StatelessWidget {
  const _Player({
    required this.id,
    required this.name,
    required this.mark,
    required this.kind,
    required this.active,
  });
  final String id, name, kind;
  final _Mark mark;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = mark == _Mark.x ? _xColor : _oColor;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.all(10),
      margin: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: active ? color.withValues(alpha: .14) : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active ? color : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Column(
        children: [
          Avatar(id: id, name: name, size: 46),
          const SizedBox(height: 6),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          kind == 'ttt'
              ? Icon(
                  mark == _Mark.x ? Icons.close_rounded : Icons.circle_outlined,
                  color: color,
                  size: 20,
                )
              : Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                  ),
                ),
        ],
      ),
    );
  }
}

/* ---------- Крестики-нолики ---------- */

class _TttBoard extends StatelessWidget {
  const _TttBoard({
    required this.g,
    required this.canPlay,
    required this.onMove,
  });
  final Game g;
  final bool canPlay;
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final b = g.board, win = g.result.line;
    return AspectRatio(
      aspectRatio: 1,
      child: Glass(
        padding: const EdgeInsets.all(10),
        radius: 28,
        child: GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < 9; i++)
              Material(
                color: win.contains(i)
                    ? (b[i] == 1 ? _xColor : _oColor).withValues(alpha: .18)
                    : p.field,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: canPlay && b[i] == 0 ? () => onMove(i) : null,
                  child: Center(
                    child: b[i] == 0
                        ? null
                        : TweenAnimationBuilder<double>(
                            key: ValueKey('$i-${b[i]}'),
                            tween: Tween(begin: 0, end: 1),
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeOutBack,
                            builder: (_, v, _) => Transform.scale(
                              scale: v,
                              child: Icon(
                                b[i] == 1
                                    ? Icons.close_rounded
                                    : Icons.circle_outlined,
                                size: 64,
                                color: b[i] == 1 ? _xColor : _oColor,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/* ---------- 4 в ряд ---------- */

class _C4Board extends StatelessWidget {
  const _C4Board({
    required this.g,
    required this.canPlay,
    required this.onMove,
  });
  final Game g;
  final bool canPlay;
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) {
    final b = g.board, win = g.result.line;
    final lastCol = g.moves.isEmpty ? -1 : g.moves.last;
    return AspectRatio(
      aspectRatio: c4Cols / (c4Rows + .3),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF1F5FBF),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            for (var c = 0; c < c4Cols; c++)
              Expanded(
                child: GestureDetector(
                  onTap: canPlay && dropRow(b, c) >= 0 ? () => onMove(c) : null,
                  child: Container(
                    color: Colors.transparent,
                    child: Column(
                      children: [
                        for (var r = c4Rows - 1; r >= 0; r--)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: LayoutBuilder(
                                builder: (context, box) {
                                  final v = b[r * c4Cols + c];
                                  final isLast =
                                      c == lastCol &&
                                      v != 0 &&
                                      (r == c4Rows - 1 ||
                                          b[(r + 1) * c4Cols + c] == 0);
                                  final disc = Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: v == 0
                                          ? const Color(0xFF0F3F8A)
                                          : (v == 1
                                                ? const Color(0xFFFFD60A)
                                                : const Color(0xFFFF3B30)),
                                      border: win.contains(r * c4Cols + c)
                                          ? Border.all(
                                              color: Colors.white,
                                              width: 3,
                                            )
                                          : null,
                                    ),
                                  );
                                  if (!isLast) return disc;
                                  // Последняя фишка «падает» сверху
                                  return TweenAnimationBuilder<double>(
                                    key: ValueKey('drop-${g.moves.length}'),
                                    tween: Tween(
                                      begin:
                                          -(c4Rows - r) * box.maxHeight * 1.1,
                                      end: 0,
                                    ),
                                    duration: Duration(
                                      milliseconds: 180 + 60 * (c4Rows - r),
                                    ),
                                    curve: Curves.bounceOut,
                                    builder: (_, y, child) =>
                                        Transform.translate(
                                          offset: Offset(0, y),
                                          child: child,
                                        ),
                                    child: disc,
                                  );
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
