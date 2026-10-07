// server/src/game/engine.ts'nin Dart karşılığı. Sunucu yetkilidir; istemci bu motoru
// aktif oyuncunun hareketlerini anında göstermek (tahmin) ve testler için kullanır.
// Uyumluluk shared/fixtures ile test edilir.
import 'dart:math';

import 'pieces.dart';

const boardWidth = 11; // 11×20 görünür alan (klasik 10×20'den bilinçli olarak farklı)
const boardHeight = 22;
const hiddenRows = 2;
const _linePoints = [0, 10, 30, 60, 100];

/// Kombo çarpanı 2^(kombo-1); bu komboda tavan yapar (x32)
const _comboCap = 6;

/// Üst üste bu kadar el satır silinmezse kombo biter
const _comboMisses = 2;

/// Kaç parçada bir hız kademesi artar (oyun level'sız, sadece zamanla hızlanır)
const _piecesPerSpeedStep = 25;

/// Hız kademesi başına yerçekimi (ms/satır): her kademe ~%8 hızlanır, en sonda 10 kat hızlı
const _gravityMs = [
  1000,
  920,
  846,
  779,
  716,
  659,
  606,
  558,
  513,
  472,
  434,
  400,
  368,
  338,
  311,
  286,
  263,
  242,
  223,
  205,
  189,
  174,
  160,
  147,
  135,
  124,
  114,
  105,
  100,
];
const _lockDelayMs = 500;
const _maxLockResets = 15;

const actions = ['L', 'R', 'CW', 'CCW', 'SD', 'HD'];

class Rng {
  int _s;
  Rng(int seed) : _s = seed & 0xffffffff;

  static int _imul(int a, int b) => (a * b) & 0xffffffff;

  int nextU32() {
    _s = (_s + 0x6d2b79f5) & 0xffffffff;
    var t = _s;
    t = _imul(t ^ (t >> 15), t | 1);
    t = (t ^ (t + _imul(t ^ (t >> 7), t | 61))) & 0xffffffff;
    return (t ^ (t >> 14)) & 0xffffffff;
  }

  int nextInt(int n) => nextU32() % n;
}

class QueuedPiece {
  final String type;
  final bool diamond;

  /// Elmaslı karenin rot 0 tablosundaki sırası (0-3); diamond=false ise 0
  final int gemCell;
  const QueuedPiece(this.type, this.diamond, this.gemCell);

  factory QueuedPiece.fromJson(Map<String, dynamic> j) =>
      QueuedPiece(j['type'] as String, j['diamond'] as bool, j['gemCell'] as int);
  Map<String, dynamic> toJson() => {'type': type, 'diamond': diamond, 'gemCell': gemCell};
}

class ActivePiece {
  String type;
  bool diamond;
  int gemCell;
  int x, y, rot, owner;
  ActivePiece({
    required this.type,
    required this.diamond,
    required this.gemCell,
    required this.x,
    required this.y,
    required this.rot,
    required this.owner,
  });

  factory ActivePiece.fromJson(Map<String, dynamic> j) => ActivePiece(
    type: j['type'] as String,
    diamond: j['diamond'] as bool,
    gemCell: j['gemCell'] as int,
    x: j['x'] as int,
    y: j['y'] as int,
    rot: j['rot'] as int,
    owner: j['owner'] as int,
  );
  Map<String, dynamic> toJson() => {
    'type': type,
    'diamond': diamond,
    'gemCell': gemCell,
    'x': x,
    'y': y,
    'rot': rot,
    'owner': owner,
  };
  ActivePiece copy() => ActivePiece(type: type, diamond: diamond, gemCell: gemCell, x: x, y: y, rot: rot, owner: owner);

  /// Elmaslı karenin tahtadaki konumu (elmaslı değilse null)
  Cell? get gemPos {
    if (!diamond) return null;
    final (gx, gy) = gemCellOf(type, rot, gemCell);
    return (x + gx, y + gy);
  }
}

class LockEvent {
  final int owner, cleared, points;

  /// Bu kilitlenmede silinen satırlardaki elmas sayısı (owner'a yazıldı)
  final int gems;

  /// Oyuncunun bu silmeyle ulaştığı seri (0 = satır silinmedi); puan çarpanı
  final int combo;
  final bool diamondPlaced, gameOver;
  LockEvent(this.owner, this.cleared, this.points, this.diamondPlaced, this.gems, this.combo, this.gameOver);
}

/// Sütundaki en alt boş karenin satırı; sütun tamamen doluysa -1. Delici (X) buraya iner.
int drillTargetY(List<List<String>> board, int x) {
  for (var y = boardHeight - 1; y >= 0; y--) {
    if (board[y][x] == '') return y;
  }
  return -1;
}

/// Bir parçanın tahtaya sığıp sığmadığı. board[y][x], '' boş.
bool pieceFits(List<List<String>> board, String type, int x, int y, int rot) {
  if (type == 'X') {
    // Delici: dolu kareleri yok sayar, sütundaki en alt boşluğun altına inemez
    final bx = x + 1;
    return bx >= 0 && bx < boardWidth && y <= drillTargetY(board, bx);
  }
  for (final (cx, cy) in cellsOf(type, rot)) {
    final bx = x + cx, by = y + cy;
    if (bx < 0 || bx >= boardWidth || by >= boardHeight) return false;
    if (by >= 0 && board[by][bx] != '') return false;
  }
  return true;
}

/// Kilitlemeyen hareketler (L, R, CW, CCW, SD) için saf hesaplama. Başarısızsa null.
/// İstemci tahmini bunu kullanır; Game de aynı kuralları uygular.
ActivePiece? applyMove(List<List<String>> board, ActivePiece p, String a) {
  final n = p.copy();
  switch (a) {
    case 'L':
    case 'R':
      n.x += a == 'L' ? -1 : 1;
      return pieceFits(board, n.type, n.x, n.y, n.rot) ? n : null;
    case 'SD':
      n.y++;
      return pieceFits(board, n.type, n.x, n.y, n.rot) ? n : null;
    case 'CW':
    case 'CCW':
      final to = (p.rot + (a == 'CW' ? 1 : -1) + 4) % 4;
      for (final (dx, dy) in kicksFor(p.type, p.rot, to)) {
        if (pieceFits(board, p.type, p.x + dx, p.y + dy, to)) {
          return n
            ..x = p.x + dx
            ..y = p.y + dy
            ..rot = to;
        }
      }
      return null;
  }
  return null;
}

int ghostYOf(List<List<String>> board, ActivePiece p) {
  var y = p.y;
  while (pieceFits(board, p.type, p.x, y + 1, p.rot)) {
    y++;
  }
  return y;
}

List<List<String>> parseBoard(String s) => List.generate(
  boardHeight,
  (y) => List.generate(boardWidth, (x) {
    final c = s[y * boardWidth + x];
    return c == '.' ? '' : c;
  }),
);

/// Elmaslı karelerin gösterimi: '*' elmas, '.' yok
List<List<int>> parseGems(String s) =>
    List.generate(boardHeight, (y) => List.generate(boardWidth, (x) => s[y * boardWidth + x] == '*' ? 1 : 0));

class Game {
  final String mode;
  final int seed;
  final List<List<String>> board = List.generate(boardHeight, (_) => List.filled(boardWidth, ''));

  /// gems[y][x]: 1 = bu karede elmas var
  final List<List<int>> gems = List.generate(boardHeight, (_) => List.filled(boardWidth, 0));
  late ActivePiece piece;
  int pieceIndex = -1;
  final List<QueuedPiece> queue = [];
  final List<int> scores = [0, 0];
  final List<int> diamonds = [0, 0];

  /// Her oyuncunun kendi parçalarıyla üst üste satır silme serisi
  final List<int> combos = [0, 0];

  /// Seri sürerken oyuncunun art arda satır silemediği el sayısı
  final List<int> comboMisses = [0, 0];
  int lines = 0;
  bool over = false;

  final Rng _bagRng;
  final Rng _diamondRng;
  final Rng _drillRng;
  final int diamondPermille;
  final int drillPermille;
  int _gravityAcc = 0, _lockAcc = 0, _lockResets = 0;

  Game(int seed, {required this.mode, this.diamondPermille = 30, this.drillPermille = 15})
    : seed = seed & 0xffffffff,
      _bagRng = Rng(seed),
      _diamondRng = Rng((seed ^ 0x9e3779b9) & 0xffffffff),
      _drillRng = Rng((seed ^ 0x85ebca6b) & 0xffffffff) {
    _fillQueue();
    _spawn();
  }

  int get activePlayer => pieceIndex % 2;
  int get gravityMs => _gravityMs[min(pieceIndex ~/ _piecesPerSpeedStep, _gravityMs.length - 1)];

  ({bool ok, LockEvent? lock}) input(int player, String action) {
    if (over || player != activePlayer) return (ok: false, lock: null);
    if (action == 'HD') {
      while (pieceFits(board, piece.type, piece.x, piece.y + 1, piece.rot)) {
        piece.y++;
      }
      return (ok: true, lock: _lock());
    }
    final n = applyMove(board, piece, action);
    if (n == null) return (ok: false, lock: null);
    piece = n;
    if (action == 'SD') {
      _gravityAcc = 0;
    } else {
      _onMoved();
    }
    return (ok: true, lock: null);
  }

  LockEvent? advance(int ms) {
    if (over) return null;
    if (!pieceFits(board, piece.type, piece.x, piece.y + 1, piece.rot)) {
      _lockAcc += ms;
      return _lockAcc >= _lockDelayMs ? _lock() : null;
    }
    _gravityAcc += ms;
    while (_gravityAcc >= gravityMs) {
      _gravityAcc -= gravityMs;
      if (!pieceFits(board, piece.type, piece.x, piece.y + 1, piece.rot)) break;
      piece.y++;
    }
    return null;
  }

  String boardString() => board.map((r) => r.map((c) => c == '' ? '.' : c).join()).join();
  String gemString() => gems.map((r) => r.map((g) => g == 1 ? '*' : '.').join()).join();

  void _onMoved() {
    if (_lockResets < _maxLockResets) {
      _lockAcc = 0;
      _lockResets++;
    }
  }

  LockEvent _lock() {
    final p = piece;
    final mark = p.owner == 0 ? p.type : p.type.toLowerCase();
    for (final (cx, cy) in cellsOf(p.type, p.rot)) {
      final by = p.y + cy;
      if (by >= 0) board[by][p.x + cx] = mark;
    }
    final gp = p.gemPos;
    if (gp != null && gp.$2 >= 0) gems[gp.$2][gp.$1] = 1;

    // Silinen satırlardaki elmaslar satırı silen oyuncuya gider
    var cleared = 0, gemCount = 0;
    for (var y = boardHeight - 1; y >= 0;) {
      if (board[y].every((c) => c != '')) {
        gemCount += gems[y].fold(0, (a, b) => a + b);
        board.removeAt(y);
        board.insert(0, List.filled(boardWidth, ''));
        gems.removeAt(y);
        gems.insert(0, List.filled(boardWidth, 0));
        cleared++;
      } else {
        y--;
      }
    }
    // Kombo: oyuncunun kendi parçası satır sildikçe artar; üst üste 2 elinde silmezse biter
    if (cleared > 0) {
      combos[p.owner]++;
      comboMisses[p.owner] = 0;
    } else if (++comboMisses[p.owner] >= _comboMisses) {
      combos[p.owner] = 0;
      comboMisses[p.owner] = 0;
    }
    final combo = combos[p.owner];
    // Puan = satır puanı × 2^(kombo-1). Level puanı etkilemez, sadece hızı artırır.
    final points = cleared > 0 ? _linePoints[cleared] * (1 << (min(combo, _comboCap) - 1)) : 0;
    scores[p.owner] += points;
    diamonds[p.owner] += gemCount;
    lines += cleared;
    _spawn();
    return LockEvent(p.owner, cleared, points, p.diamond, gemCount, combo, over);
  }

  void _spawn() {
    final next = queue.removeAt(0);
    _fillQueue();
    pieceIndex++;
    piece = ActivePiece(
      type: next.type,
      diamond: next.diamond,
      gemCell: next.gemCell,
      x: (boardWidth - 3) ~/ 2,
      // Parça doğduğu anda tamamı görünsün: en üst karesi görünür alanın ilk satırında
      y: hiddenRows - cellsOf(next.type, 0).map((c) => c.$2).reduce(min),
      rot: 0,
      owner: activePlayer,
    );
    _gravityAcc = 0;
    _lockAcc = 0;
    _lockResets = 0;
    if (!pieceFits(board, piece.type, piece.x, piece.y, 0)) over = true;
  }

  void _fillQueue() {
    while (queue.length < 6) {
      final bag = [...pieceTypes];
      for (var i = bag.length - 1; i > 0; i--) {
        final j = _bagRng.nextInt(i + 1);
        final t = bag[i];
        bag[i] = bag[j];
        bag[j] = t;
      }
      for (final bagType in bag) {
        final drill = _drillRng.nextInt(1000) < drillPermille;
        final diamond = _diamondRng.nextInt(1000) < diamondPermille;
        final gemCell = diamond ? _diamondRng.nextInt(4) : 0;
        // Delici tek kare her zaman elmas: joker gibi araya girer, ödül getirir
        queue.add(QueuedPiece(drill ? 'X' : bagType, diamond || drill, drill ? 0 : gemCell));
      }
    }
  }
}
