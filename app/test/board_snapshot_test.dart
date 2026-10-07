// Görsel kontrol: tahtayı farklı anlarda PNG olarak kaydeder (SNAP_DIR verilirse).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:duodrop/game/engine.dart';
import 'package:duodrop/game/match_state.dart';
import 'package:duodrop/ui/board_view.dart';
import 'package:duodrop/ui/theme.dart';

void main() {
  final dir = Platform.environment['SNAP_DIR'];

  MatchState staged() {
    final g = Game(3, mode: 'versus', diamondPermille: 0);
    // Alt 4 satırı karışık sahiplerle doldur; en alttaki tamamen dolu (patlayacak)
    const types = 'IOTSZJLiotszjl';
    for (var y = boardHeight - 4; y < boardHeight; y++) {
      for (var x = 0; x < boardWidth; x++) {
        if (y < boardHeight - 1 && (x + y) % 4 == 0) continue;
        g.board[y][x] = types[(x * 3 + y) % types.length];
      }
    }
    g.gems[boardHeight - 2][5] = 1;
    final m = MatchState({
      'matchId': 'm',
      'mode': 'versus',
      'you': 0,
      'players': [
        {'id': 'a', 'name': 'A', 'level': 1},
        {'id': 'b', 'name': 'B', 'level': 1},
      ],
      'state': {
        'board': g.boardString(),
        'gems': g.gemString(),
        'piece':
            (g.piece
                  ..x = 1
                  ..y = 6)
                .toJson(),
        'idx': 0,
        'active': 0,
        'queue': g.queue.take(5).map((q) => q.toJson()).toList(),
        'scores': [0, 0],
        'diamonds': [0, 0],
        'combos': [0, 0],
        'lines': 0,
        'gravityMs': 1000,
      },
    }, (_) {});
    return m;
  }

  Future<void> snap(WidgetTester t, MatchState m, String name) async {
    final key = GlobalKey();
    t.view.physicalSize = const Size(660, 1200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(width: 330, child: BoardView(m: m)),
            ),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 16));
    if (dir == null) return;
    await t.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 2);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  LockInfo lockAt(MatchState m, int ageMs) {
    final pre = m.board.map((r) => [...r]).toList();
    return (
      owner: 0,
      cleared: 1,
      gems: 0,
      points: 10,
      combo: 2,
      at: DateTime.now().millisecondsSinceEpoch - ageMs,
      rows: [boardHeight - 1],
      preBoard: pre,
      preGems: m.gems.map((r) => [...r]).toList(),
    );
  }

  testWidgets('normal: gözler düşen parçaya bakar', (t) async {
    await snap(t, staged(), '1_normal');
  });

  testWidgets('ıkınma: dolu satırda gözler kısılır', (t) async {
    final m = staged();
    m.lastLock = lockAt(m, 200);
    await snap(t, m, '2_squint');
  });

  testWidgets('patlama', (t) async {
    final m = staged();
    m.lastLock = lockAt(m, squintMs + 60);
    await snap(t, m, '3_explode_early');
    m.lastLock = lockAt(m, squintMs + 200);
    await snap(t, m, '4_explode_mid');
  });
}
