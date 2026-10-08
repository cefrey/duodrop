// İki yaratık tarzının karşılaştırma görseli (PREVIEW_DIR verilirse yazar).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:duodrop/ui/creature.dart';
import 'package:duodrop/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void paintStyle(Canvas c, Offset o, CreatureStyle style, Color me, Color opp) {
  creatureStyle = style;
  const w = 1000.0;
  c.drawRect(Rect.fromLTWH(o.dx, o.dy, w, 760), Paint()..color = AppColors.boardBg);
  // Üst sıra: büyük örnekler
  const cs = 150.0;
  final tiles = <void Function(Rect)>[
    (r) => drawCreature(c, r, me, look: const Offset(0.5, -0.6)),
    (r) => drawCreature(c, r, opp, look: const Offset(-0.5, -0.6)),
    (r) => drawCreature(c, r, me, look: const Offset(0, -0.8), diamond: true, t: 0.25),
    (r) => drawCreature(c, r, me, look: const Offset(0, 0.9), drill: true, t: 0.25),
    (r) => drawCreature(c, r, opp, blink: 1),
    (r) => drawCreature(c, r, me, squint: 1),
  ];
  for (var i = 0; i < tiles.length; i++) {
    tiles[i](Rect.fromLTWH(o.dx + 25 + i * (cs + 12), o.dy + 25, cs, cs));
  }
  // Alt: oyun boyutunda tahta kesiti (11 sütun) + düşen parça; gözler parçaya bakar
  const s = 60.0;
  final bx = o.dx + (w - 11 * s) / 2, by = o.dy + 230;
  c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(bx - 6, by - 6, 11 * s + 12, 8 * s + 12), const Radius.circular(14)),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = AppColors.neon.withValues(alpha: 0.7),
  );
  final target = Offset(bx + 6.5 * s, by + 1 * s);
  Offset look(Rect r) {
    final d = target - r.center;
    return d / d.distance * (d.distance / (s * 2.5)).clamp(0.0, 1.0);
  }

  const rows = ['ooo.mmmo.mm', 'omm.mmoooom', 'mmoomoom.oo'];
  for (var y = 0; y < rows.length; y++) {
    for (var x = 0; x < 11; x++) {
      final ch = rows[y][x];
      if (ch == '.') continue;
      final r = Rect.fromLTWH(bx + x * s, by + (5 + y) * s, s, s);
      drawCreature(
        c,
        r,
        ch == 'o' ? me : opp,
        look: look(r),
        diamond: x == 4 && y == 1,
        blink: x == 9 && y == 2 ? 1 : 0,
        t: 0.25,
      );
    }
  }
  for (final (x, y) in [(6, 0), (5, 1), (6, 1), (7, 1)]) {
    drawCreature(c, Rect.fromLTWH(bx + x * s, by + y * s, s, s), me, look: const Offset(0, 0.8));
  }
}

void main() {
  final dir = Platform.environment['PREVIEW_DIR'];
  testWidgets('tarz karşılaştırma', (t) async {
    if (dir == null) return;
    await t.runAsync(() async {
      for (final (name, style, me) in [
        ('A_sevimli_neon', CreatureStyle.cute, AppColors.neon),
        ('B_karanlik_neon', CreatureStyle.cyber, AppColors.neon),
      ]) {
        final rec = ui.PictureRecorder();
        paintStyle(Canvas(rec), Offset.zero, style, me, AppColors.opponent);
        final img = await rec.endRecording().toImage(1000, 760);
        final b = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$dir/$name.png').writeAsBytesSync(b!.buffer.asUint8List());
      }
    });
  });
}
