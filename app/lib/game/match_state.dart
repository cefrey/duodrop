import 'package:flutter/foundation.dart';

import 'engine.dart';

class PlayerInfo {
  final String id, name;
  final String? avatarUrl;
  final int level;
  PlayerInfo(this.id, this.name, this.avatarUrl, this.level);
  factory PlayerInfo.fromJson(Map<String, dynamic> j) =>
      PlayerInfo(j['id'] as String, j['name'] as String, j['avatarUrl'] as String?, j['level'] as int);
}

/// Son kilitlenme olayı. rows/preBoard/preGems: satır silindiyse, silinmeden önceki hâl (patlama animasyonu için)
typedef LockInfo = ({
  int owner,
  int cleared,
  int gems,
  int points,
  int combo,
  int at,
  List<int> rows,
  List<List<String>>? preBoard,
  List<List<int>>? preGems,
});

class GameOverInfo {
  final String reason;
  final int? quitter;
  final List<({int score, int diamonds})> rewards;
  GameOverInfo(this.reason, this.quitter, this.rewards);
}

/// Maç sonu kalıcı kazanımlar (sunucu kaydettikten sonra gelir)
class MatchProgress {
  final String outcome;
  final int xpGained, levelBefore, level, xp, xpNext;
  MatchProgress(this.outcome, this.xpGained, this.levelBefore, this.level, this.xp, this.xpNext);
  bool get leveledUp => level > levelBefore;
}

/// Bir maçın istemci tarafı durumu. Sunucu yetkilidir; aktif oyuncunun kendi
/// hareketleri ack gelmeden ekranda gösterilir (tahmin), ack gelince uzlaştırılır.
class MatchState extends ChangeNotifier {
  final String matchId;
  final String mode;
  final int you;
  final List<PlayerInfo> players;
  final void Function(Map<String, dynamic>) _send;

  List<List<String>> board = parseBoard('.' * (boardWidth * boardHeight));

  /// gems[y][x]: 1 = tahtadaki elmaslı kare
  List<List<int>> gems = parseGems('.' * (boardWidth * boardHeight));
  late ActivePiece piece; // ekranda gösterilen (tahminli)
  late ActivePiece _serverPiece;
  int idx = 0;
  List<QueuedPiece> queue = [];
  List<int> scores = [0, 0];
  List<int> diamonds = [0, 0];
  List<int> combos = [0, 0];
  int lines = 0;
  bool opponentConnected = true;
  GameOverInfo? result;
  MatchProgress? progress;

  /// Son kilitlenme olayı (efekt göstermek için)
  /// gems: bu kilitlenmede satırı silinerek toplanan elmas sayısı
  ///
  /// rows/preBoard/preGems: satır silindiyse, silinmeden önceki hâl (patlama animasyonu için)
  LockInfo? lastLock;

  int _seq = 0;
  final List<(int, String)> _pending = [];

  MatchState(Map<String, dynamic> start, this._send)
    : matchId = start['matchId'] as String,
      mode = start['mode'] as String,
      you = start['you'] as int,
      players = (start['players'] as List).map((p) => PlayerInfo.fromJson(p as Map<String, dynamic>)).toList() {
    _applyState(start['state'] as Map<String, dynamic>);
  }

  int get active => idx % 2;
  bool get myTurn => active == you && result == null;
  int get opponent => 1 - you;
  int get ghostY => ghostYOf(board, piece);

  void restart(Map<String, dynamic> start) {
    _pending.clear();
    _applyState(start['state'] as Map<String, dynamic>);
    notifyListeners();
  }

  void input(String a) {
    if (!myTurn) return;
    final seq = ++_seq;
    if (a != 'HD') {
      final n = applyMove(board, piece, a);
      if (n == null) return; // imkânsız hareketi göndermeye gerek yok
      piece = n;
      _pending.add((seq, a));
      notifyListeners();
    }
    _send({'t': 'input', 'seq': seq, 'a': a});
  }

  void onMessage(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'ack':
        _pending.removeWhere((p) => p.$1 <= (m['seq'] as int));
        _setServerPiece(m['piece'] as Map<String, dynamic>);
      case 'piece':
        if (m['idx'] == idx) _setServerPiece(m['piece'] as Map<String, dynamic>);
      case 'locked':
        final l = m['lock'] as Map<String, dynamic>;
        lastLock = (
          owner: l['owner'] as int,
          cleared: l['cleared'] as int,
          gems: l['gems'] as int,
          points: l['points'] as int,
          combo: l['combo'] as int,
          at: DateTime.now().millisecondsSinceEpoch,
          rows: List<int>.from(l['rows'] as List? ?? const []),
          preBoard: l['preBoard'] == null ? null : parseBoard(l['preBoard'] as String),
          preGems: l['preGems'] == null ? null : parseGems(l['preGems'] as String),
        );
        _pending.clear();
        _applyState(m['state'] as Map<String, dynamic>);
      case 'opponent':
        opponentConnected = m['connected'] as bool;
      case 'gameOver':
        result = GameOverInfo(
          m['reason'] as String,
          m['quitter'] as int?,
          (m['rewards'] as List).map((r) => (score: r['score'] as int, diamonds: r['diamonds'] as int)).toList(),
        );
        scores = List<int>.from(m['scores'] as List);
        diamonds = List<int>.from(m['diamonds'] as List);
      case 'progress':
        final u = m['user'] as Map<String, dynamic>;
        progress = MatchProgress(
          m['outcome'] as String,
          m['xpGained'] as int,
          m['levelBefore'] as int,
          u['level'] as int,
          u['xp'] as int,
          u['xpNext'] as int,
        );
      default:
        return;
    }
    notifyListeners();
  }

  void _setServerPiece(Map<String, dynamic> j) {
    final sp = ActivePiece.fromJson(j);
    _serverPiece = sp;
    // Onaylanmamış hareketleri sunucu konumunun üstüne yeniden uygula
    var p = sp;
    for (final (_, a) in _pending) {
      p = applyMove(board, p, a) ?? p;
    }
    piece = p;
  }

  void _applyState(Map<String, dynamic> s) {
    board = parseBoard(s['board'] as String);
    gems = parseGems(s['gems'] as String);
    idx = s['idx'] as int;
    _serverPiece = ActivePiece.fromJson(s['piece'] as Map<String, dynamic>);
    piece = _serverPiece.copy();
    queue = (s['queue'] as List).map((q) => QueuedPiece.fromJson(q as Map<String, dynamic>)).toList();
    scores = List<int>.from(s['scores'] as List);
    diamonds = List<int>.from(s['diamonds'] as List);
    combos = List<int>.from(s['combos'] as List);
    lines = s['lines'] as int;
  }
}
