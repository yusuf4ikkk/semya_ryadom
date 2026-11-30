// =============================================================================
// games.dart — правила игр (без экрана и сети, проверяются тестами).
//   ttt — крестики-нолики: поле 3×3, ход — номер клетки 0…8.
//   c4  — «4 в ряд»: поле 7 столбцов × 6 рядов, ход — номер столбца 0…6,
//         фишка падает на самый нижний свободный ряд.
// =============================================================================

import 'models.dart';

const c4Cols = 7, c4Rows = 6;

/// Итог партии
typedef GameResult = ({
  bool over,
  String? winner,
  List<int> line,
}); // line — клетки выигрышного ряда

extension GameRules on Game {
  /// Чей ход сейчас
  String get turn => moves.length.isEven ? x : o;

  /// Поле: для ttt — 9 клеток, для c4 — 42 (ряд * 7 + столбец, ряд 0 — нижний).
  /// 0 — пусто, 1 — фишка x, 2 — фишка o.
  List<int> get board {
    if (kind == 'ttt') {
      final b = List.filled(9, 0);
      for (var i = 0; i < moves.length; i++) {
        b[moves[i]] = i.isEven ? 1 : 2;
      }
      return b;
    }
    final b = List.filled(c4Cols * c4Rows, 0);
    for (var i = 0; i < moves.length; i++) {
      final row = dropRow(b, moves[i]);
      if (row >= 0) b[row * c4Cols + moves[i]] = i.isEven ? 1 : 2;
    }
    return b;
  }

  /// Можно ли так сходить (без учёта того, чей ход)
  bool canMove(int m) {
    if (result.over) return false;
    if (kind == 'ttt') return m >= 0 && m < 9 && !moves.contains(m);
    return m >= 0 && m < c4Cols && dropRow(board, m) >= 0;
  }

  /// Проверка всей партии: каждый ход допустим в своей позиции
  bool get valid {
    final g = Game(
      id: id,
      kind: kind,
      x: x,
      o: o,
      moves: [],
      ts: ts,
      conv: conv,
    );
    for (final m in moves) {
      if (!g.canMove(m)) return false;
      g.moves.add(m);
    }
    return true;
  }

  GameResult get result {
    final b = board;
    final lines = kind == 'ttt' ? _tttLines : _c4Lines;
    for (final l in lines) {
      final v = b[l[0]];
      if (v != 0 && l.every((i) => b[i] == v)) {
        return (over: true, winner: v == 1 ? x : o, line: l);
      }
    }
    final full = kind == 'ttt'
        ? moves.length >= 9
        : moves.length >= c4Cols * c4Rows;
    return (over: full, winner: null, line: const []);
  }
}

/// Нижний свободный ряд в столбце (или -1, если столбец полон)
int dropRow(List<int> b, int col) {
  for (var r = 0; r < c4Rows; r++) {
    if (b[r * c4Cols + col] == 0) return r;
  }
  return -1;
}

const _tttLines = [
  [0, 1, 2], [3, 4, 5], [6, 7, 8], // ряды
  [0, 3, 6], [1, 4, 7], [2, 5, 8], // столбцы
  [0, 4, 8], [2, 4, 6], // диагонали
];

/// Все четвёрки «4 в ряд»: горизонтали, вертикали, обе диагонали
final List<List<int>> _c4Lines = () {
  final out = <List<int>>[];
  for (var r = 0; r < c4Rows; r++) {
    for (var c = 0; c < c4Cols; c++) {
      for (final (dr, dc) in const [(0, 1), (1, 0), (1, 1), (1, -1)]) {
        final cells = <int>[];
        for (var k = 0; k < 4; k++) {
          final rr = r + dr * k, cc = c + dc * k;
          if (rr < 0 || rr >= c4Rows || cc < 0 || cc >= c4Cols) break;
          cells.add(rr * c4Cols + cc);
        }
        if (cells.length == 4) out.add(cells);
      }
    }
  }
  return out;
}();

/// Название игры
String gameName(String kind) => kind == 'ttt' ? 'Крестики-нолики' : '4 в ряд';
