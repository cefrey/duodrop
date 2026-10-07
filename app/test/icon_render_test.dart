// Uygulama ikonunu oyunun kendi yaratık çizimiyle üretir.
// ICON_DIR verilirse 1024×1024 PNG'leri oraya yazar:
//   icon.png            → tam ikon (arka plan + yaratıklar)
//   icon_foreground.png → Android adaptive ikon ön planı (şeffaf, güvenli alanda)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:duodrop/ui/creature.dart';
import 'package:duodrop/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const bgTop = Color(0xFF0F2A1C);
const bgBottom = Color(0xFF030805);

void paintBackground(Canvas c, double s) {
  c.drawRect(
    Rect.fromLTWH(0, 0, s, s),
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [bgTop, bgBottom],
      ).createShader(Rect.fromLTWH(0, 0, s, s)),
  );
}

/// "Duo": iki kocaman yaratık (mavi + pembe) tepelerinde parlayan elmasa bakıyor.
void paintCreatures(Canvas c, double s, {double scale = 1}) {
  final cs = s * 0.34 * scale;
  final gap = cs * 0.06;
  final cy = s / 2 + cs * 0.32;
  final gem = Offset(s / 2, s / 2 - cs * 0.62);
  final left = Rect.fromCenter(center: Offset(s / 2 - cs / 2 - gap / 2, cy), width: cs, height: cs);
  final right = Rect.fromCenter(center: Offset(s / 2 + cs / 2 + gap / 2, cy), width: cs, height: cs);
  Offset look(Rect r) {
    final d = gem - r.center;
    return d / d.distance * 0.95;
  }

  // Elmas parıltısı
  c.drawCircle(
    gem,
    cs * 0.42,
    Paint()
      ..color = AppColors.diamond.withValues(alpha: 0.45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, cs * 0.22),
  );
  drawCreature(c, left, AppColors.players[0], look: look(left));
  drawCreature(c, right, AppColors.players[1], look: look(right));
  drawDiamond(c, gem, cs * 0.26);
  // Küçük ışıltılar
  final spark = Paint()..color = Colors.white.withValues(alpha: 0.9);
  for (final (dx, dy, r) in [(-0.42, -0.12, 0.035), (0.4, -0.3, 0.028), (0.3, 0.12, 0.02)]) {
    c.drawCircle(gem + Offset(dx * cs, dy * cs), r * cs, spark);
  }
}

Future<void> savePng(String path, double size, void Function(Canvas) draw) async {
  final rec = ui.PictureRecorder();
  draw(Canvas(rec));
  final img = await rec.endRecording().toImage(size.toInt(), size.toInt());
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  final dir = Platform.environment['ICON_DIR'];
  testWidgets('ikon üret', (t) async {
    if (dir == null) return;
    await t.runAsync(() async {
      const s = 1024.0;
      await savePng('$dir/icon.png', s, (c) {
        paintBackground(c, s);
        paintCreatures(c, s);
      });
      // Adaptive ikon ön planı (flutter_launcher_icons ayrıca %16 kenar boşluğu ekler)
      await savePng('$dir/icon_foreground.png', s, (c) => paintCreatures(c, s));
    });
  });
}
