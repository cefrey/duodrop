import 'dart:math';

import 'package:flutter/material.dart';

import '../game/engine.dart';
import '../game/match_state.dart';
import '../game/pieces.dart';
import 'creature.dart';
import 'theme.dart';

export 'creature.dart' show drawDiamond;

/// Ortak tahta + dokunmatik kontroller.
/// Dokun: döndür · yatay kaydır: sağ/sol · yavaş aşağı: yumuşak düşür · hızlı aşağı fırlat: sert düşür
class BoardView extends StatefulWidget {
  final MatchState m;
  const BoardView({super.key, required this.m});

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> with SingleTickerProviderStateMixin {
  double _dx = 0, _dy = 0;
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(seconds: 2))
    ..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: boardWidth / (boardHeight - hiddenRows),
      child: LayoutBuilder(
        builder: (context, c) {
          final cell = c.maxWidth / boardWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.m.input('CW'),
            onPanStart: (_) => _dx = _dy = 0,
            onPanUpdate: (d) {
              _dx += d.delta.dx;
              _dy += d.delta.dy;
              while (_dx.abs() >= cell) {
                widget.m.input(_dx > 0 ? 'R' : 'L');
                _dx -= cell * _dx.sign;
              }
              while (_dy >= cell) {
                widget.m.input('SD');
                _dy -= cell;
              }
            },
            onPanEnd: (d) {
              final v = d.velocity.pixelsPerSecond;
              if (v.dy > 1400 && v.dy.abs() > v.dx.abs() * 1.5) widget.m.input('HD');
            },
            child: AnimatedBuilder(
              animation: Listenable.merge([widget.m, _anim]),
              builder: (_, _) => CustomPaint(painter: _BoardPainter(widget.m, _anim.value)),
            ),
          );
        },
      ),
    );
  }
}

/// Satır silinirken: önce gözler kısılır (ıkınma), sonra satır patlar
const squintMs = 260;
const explodeMs = 380;

class _BoardPainter extends CustomPainter {
  final MatchState m;
  final double t;
  _BoardPainter(this.m, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final cs = size.width / boardWidth;
    final now = DateTime.now().millisecondsSinceEpoch;
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14));
    canvas.drawRRect(r, Paint()..color = AppColors.boardBg);

    // Aktif oyuncunun rengiyle nabız gibi atan çerçeve
    final activeColor = AppColors.player(m.active, m.you);
    final pulse = sin(t * 2 * pi).abs();
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = activeColor.withValues(alpha: 0.25 + 0.25 * pulse)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = activeColor.withValues(alpha: 0.55 + 0.35 * sin(t * 2 * pi).abs()),
    );
    canvas.save();
    canvas.clipRRect(r);

    // Arka plan: kare ızgara yerine hafif noktalar
    final dot = Paint()..color = AppColors.grid;
    for (var y = 0; y < boardHeight - hiddenRows; y++) {
      for (var x = 0; x < boardWidth; x++) {
        canvas.drawCircle(Offset((x + 0.5) * cs, (y + 0.5) * cs), cs * 0.06, dot);
      }
    }

    // Satır patlaması sürüyor mu?
    final l = m.lastLock;
    final lockAge = l == null ? 1 << 30 : now - l.at;
    final animating = l != null && l.rows.isNotEmpty && l.preBoard != null && lockAge < squintMs + explodeMs;
    final board = animating ? l.preBoard! : m.board;
    final gems = animating ? l.preGems! : m.gems;
    final squint = animating ? (lockAge / (squintMs * 0.5)).clamp(0.0, 1.0) : 0.0;
    final explode = animating && lockAge >= squintMs ? (lockAge - squintMs) / explodeMs : -1.0;

    // Patlarken ekran sarsıntısı
    if (explode >= 0) {
      final k = cs * 0.14 * (1 - explode);
      canvas.translate(sin(lockAge * 0.9) * k, cos(lockAge * 1.3) * k * 0.7);
    }

    // Gözlerin baktığı nokta: düşen parçanın merkezi
    Offset? target;
    if (m.result == null) {
      final cells = cellsOf(m.piece.type, m.piece.rot);
      final ax = cells.map((c) => c.$1).reduce((a, b) => a + b) / cells.length;
      final ay = cells.map((c) => c.$2).reduce((a, b) => a + b) / cells.length;
      target = Offset((m.piece.x + ax + 0.5) * cs, (m.piece.y + ay - hiddenRows + 0.5) * cs);
    }
    Offset lookFrom(Offset c) {
      if (target == null) return Offset.zero;
      final d = target - c;
      final dist = d.distance;
      if (dist < 1) return Offset.zero;
      return d / dist * min(1.0, dist / (cs * 2.5));
    }

    final rowSet = animating ? l.rows.toSet() : const <int>{};
    for (var y = hiddenRows; y < boardHeight; y++) {
      final inRow = rowSet.contains(y);
      if (inRow && explode >= 0) continue; // patlayan satırlar aşağıda ayrıca çizilir
      for (var x = 0; x < boardWidth; x++) {
        final c = board[y][x];
        if (c.isEmpty) continue;
        final rect = Rect.fromLTWH(x * cs, (y - hiddenRows) * cs, cs, cs);
        drawCreature(
          canvas,
          rect,
          AppColors.cell(c, m.you),
          look: lookFrom(rect.center),
          blink: inRow ? 0 : blinkAt(x, y, now),
          squint: inRow ? squint : 0,
          diamond: gems[y][x] == 1,
          t: t,
        );
      }
    }

    if (explode >= 0) _explosion(canvas, size, cs, l!, board, gems, explode);

    if (m.result == null) {
      final p = m.piece;
      final color = AppColors.cell(p.owner == 0 ? p.type : p.type.toLowerCase(), m.you);
      // Hayalet: parçanın ineceği yer (yumuşak noktalı çerçeve)
      final gy = m.ghostY;
      for (final (cx, cy) in cellsOf(p.type, p.rot)) {
        final y = gy + cy - hiddenRows;
        if (y < 0) continue;
        final rect = Rect.fromLTWH((p.x + cx) * cs, y * cs, cs, cs).deflate(cs * 0.1);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(cs * 0.3)),
          Paint()..color = color.withValues(alpha: 0.18),
        );
      }
      final gp = p.gemPos;
      if (gp != null && gy + (gp.$2 - p.y) - hiddenRows >= 0) {
        final c = Offset((gp.$1 + 0.5) * cs, (gy + (gp.$2 - p.y) - hiddenRows + 0.5) * cs);
        drawDiamond(canvas, c, cs * 0.2, alpha: 0.45);
      }
      // Düşen parça: gözleri aşağı, ineceği yere bakar
      for (final (cx, cy) in cellsOf(p.type, p.rot)) {
        final y = p.y + cy - hiddenRows;
        if (y < 0) continue;
        final gem = gp != null && gp.$1 == p.x + cx && gp.$2 == p.y + cy;
        drawCreature(
          canvas,
          Rect.fromLTWH((p.x + cx) * cs, y * cs, cs, cs),
          color,
          look: const Offset(0, 0.8),
          blink: blinkAt(p.x + cx + 50, p.y + cy, now),
          diamond: gem,
          drill: p.type == 'X',
          t: t,
        );
      }
    }

    if (l != null && l.cleared > 0) _lockTexts(canvas, size, l, lockAge - squintMs);
    canvas.restore();
  }

  /// Patlayan satırlar: ışık şeridi, şişip sönen yaratıklar, saçılan parçacıklar
  void _explosion(
    Canvas canvas,
    Size size,
    double cs,
    LockInfo l,
    List<List<String>> board,
    List<List<int>> gems,
    double e,
  ) {
    final ease = Curves.easeOutCubic.transform(e.clamp(0.0, 1.0));
    final ownerColor = AppColors.player(l.owner, m.you);
    for (final y in l.rows) {
      if (y < hiddenRows) continue;
      final top = (y - hiddenRows) * cs;
      // Işık şeridi + beyaz çekirdek
      final fade = (1 - e).clamp(0.0, 1.0);
      final beam = Rect.fromLTWH(0, top + cs / 2 - cs * (0.6 + ease * 1.4), size.width, cs * (1.2 + ease * 2.8));
      canvas.drawRect(
        beam,
        Paint()
          ..color = Color.lerp(ownerColor, Colors.white, 0.45)!.withValues(alpha: 0.9 * fade)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, cs * 0.7),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, top + cs / 2 - cs * 0.18 * fade, size.width, cs * 0.36 * fade),
        Paint()
          ..color = Colors.white.withValues(alpha: fade)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, cs * 0.12),
      );
      for (var x = 0; x < boardWidth; x++) {
        final c = board[y][x];
        if (c.isEmpty) continue;
        final color = AppColors.cell(c, m.you);
        final center = Offset((x + 0.5) * cs, top + cs / 2);
        // Şişip beyazlaşarak sönen yaratık (gözler sımsıkı kapalı)
        if (e < 0.6) {
          final k = e / 0.6;
          final rect = Rect.fromCenter(center: center, width: cs * (1 + k * 0.5), height: cs * (1 + k * 0.5));
          drawCreature(
            canvas,
            rect,
            Color.lerp(color, Colors.white, k)!,
            squint: 1,
            alpha: 1 - k,
            t: t,
            diamond: gems[y][x] == 1,
          );
        }
        // Parçacıklar
        final rnd = Random(l.at ^ (x * 131 + y * 977));
        for (var i = 0; i < 12; i++) {
          final a = rnd.nextDouble() * 2 * pi;
          final v = cs * (1.5 + rnd.nextDouble() * 4.0);
          final p = center + Offset(cos(a) * v * ease, sin(a) * v * ease + cs * 2.2 * e * e);
          final sz = cs * (0.16 + rnd.nextDouble() * 0.22) * (1 - e * 0.8);
          if (sz <= 0) continue;
          final pc = i.isEven ? color : Color.lerp(color, Colors.white, 0.6)!;
          canvas.save();
          canvas.translate(p.dx, p.dy);
          canvas.rotate(a + e * 6);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: sz, height: sz),
              Radius.circular(sz * 0.3),
            ),
            Paint()..color = pc.withValues(alpha: (1 - e * 0.9).clamp(0.0, 1.0)),
          );
          if (i % 3 == 0) {
            canvas.drawCircle(
              Offset.zero,
              sz * 1.4,
              Paint()
                ..color = Colors.white.withValues(alpha: 0.5 * (1 - e))
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, sz),
            );
          }
          canvas.restore();
        }
        // Elmaslı kare patlarken elmas yukarı fırlar
        if (gems[y][x] == 1) {
          drawDiamond(canvas, center + Offset(0, -cs * 3 * ease), cs * 0.3 * (1 + ease), alpha: 1 - e);
        }
      }
    }
    // Şok dalgası halkası
    final midRow = l.rows.reduce((a, b) => a + b) / l.rows.length - hiddenRows;
    canvas.drawCircle(
      Offset(size.width / 2, (midRow + 0.5) * cs),
      size.width * 0.15 + size.width * 0.9 * ease,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cs * 0.35 * (1 - e)
        ..color = Color.lerp(ownerColor, Colors.white, 0.5)!.withValues(alpha: 0.7 * (1 - e))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, cs * 0.15),
    );
    // Tüm tahtaya kısa parlama
    if (e < 0.35) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = Colors.white.withValues(alpha: 0.22 * (1 - e / 0.35) * min(1, l.cleared / 2)),
      );
    }
  }

  /// Kazanılan puan, kombo ve elmas yazıları (patlamadan sonra)
  void _lockTexts(Canvas canvas, Size size, LockInfo l, int age) {
    if (age < 0) return;
    if (age < 1000) {
      final k = age / 1000;
      final a = (1 - k).clamp(0.0, 1.0);
      final style = TextStyle(
        color: AppColors.player(l.owner, m.you).withValues(alpha: a),
        fontWeight: FontWeight.w900,
        shadows: const [Shadow(blurRadius: 6, color: Colors.black)],
      );
      final pop = 1 + 0.25 * (1 - Curves.easeOutBack.transform(min(1, age / 250)));
      final tp = TextPainter(
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        text: TextSpan(
          children: [
            TextSpan(
              text: '+${l.points}',
              style: style.copyWith(fontSize: size.width * 0.1 * pop),
            ),
            if (l.combo >= 2)
              TextSpan(
                text: '\n${l.combo} COMBO',
                style: style.copyWith(
                  fontSize: size.width * 0.08 * pop,
                  color: const Color(0xFFFF8A3D).withValues(alpha: a),
                ),
              ),
          ],
        ),
      )..layout(maxWidth: size.width);
      final top = size.height * (l.gems > 0 ? 0.18 : 0.38) - size.height * 0.08 * k;
      tp.paint(canvas, Offset((size.width - tp.width) / 2, top));
    }
    if (l.gems > 0 && age < 1200) {
      final k = age / 1200;
      final c = Offset(size.width / 2, size.height * (0.45 - 0.15 * k));
      final a = (1 - k).clamp(0.0, 1.0);
      drawDiamond(canvas, c, size.width * 0.12 * (1 + k * 0.3), alpha: a);
      final tp = TextPainter(
        text: TextSpan(
          text: '+${l.gems}  ${l.owner == m.you ? 'Sen' : 'Rakip'}',
          style: TextStyle(
            color: AppColors.player(l.owner, m.you).withValues(alpha: a),
            fontSize: size.width * 0.08,
            fontWeight: FontWeight.w900,
            shadows: const [Shadow(blurRadius: 6, color: Colors.black)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c + Offset(-tp.width / 2, size.width * 0.16));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

/// Sıradaki parça önizlemesi (küçük kutu)
class MiniPiece extends StatelessWidget {
  final QueuedPiece piece;
  final int owner;

  /// Bakan oyuncu (renk: kendi parçan yeşil, rakibinki magenta)
  final int you;
  final double size;
  const MiniPiece({super.key, required this.piece, required this.owner, required this.you, this.size = 44});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size * 0.6,
    child: CustomPaint(painter: _MiniPainter(piece, owner, you)),
  );
}

class _MiniPainter extends CustomPainter {
  final QueuedPiece p;
  final int owner, you;
  _MiniPainter(this.p, this.owner, this.you);

  @override
  void paint(Canvas canvas, Size size) {
    final cells = cellsOf(p.type, 0);
    final minX = cells.map((c) => c.$1).reduce(min), maxX = cells.map((c) => c.$1).reduce(max);
    final minY = cells.map((c) => c.$2).reduce(min), maxY = cells.map((c) => c.$2).reduce(max);
    final w = maxX - minX + 1, h = maxY - minY + 1;
    final cs = min(size.width / 4, size.height / 2);
    final ox = (size.width - w * cs) / 2, oy = (size.height - h * cs) / 2;
    final color = AppColors.cell(owner == 0 ? p.type : p.type.toLowerCase(), you);
    for (var i = 0; i < cells.length; i++) {
      final (cx, cy) = cells[i];
      drawCreature(
        canvas,
        Rect.fromLTWH(ox + (cx - minX) * cs, oy + (cy - minY) * cs, cs, cs),
        color,
        look: const Offset(0, 0.7),
        diamond: p.diamond && i == p.gemCell,
        drill: p.type == 'X',
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniPainter old) => old.p != p || old.owner != owner || old.you != you;
}
