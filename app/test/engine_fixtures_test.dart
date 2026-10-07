import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:duodrop/game/engine.dart';

void main() {
  final dir = Directory('../shared/fixtures');
  for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
    test('fixture ${f.uri.pathSegments.last}', () {
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final g = Game(
        j['seed'] as int,
        mode: j['mode'] as String,
        diamondPermille: j['diamondPermille'] as int,
        drillPermille: j['drillPermille'] as int,
      );
      for (final s in j['steps'] as List) {
        if (s.containsKey('a')) {
          g.input(g.activePlayer, s['a'] as String);
        } else {
          g.advance(s['ms'] as int);
        }
      }
      final e = j['expect'] as Map<String, dynamic>;
      expect(g.boardString(), e['board']);
      expect(g.gemString(), e['gems']);
      expect(g.piece.toJson(), e['piece']);
      expect(g.pieceIndex, e['pieceIndex']);
      expect(g.queue.map((q) => q.toJson()).toList(), e['queue']);
      expect(g.scores, e['scores']);
      expect(g.diamonds, e['diamonds']);
      expect(g.combos, e['combos']);
      expect(g.comboMisses, e['comboMisses']);
      expect(g.lines, e['lines']);
      expect(g.over, e['over']);
    });
  }
}
