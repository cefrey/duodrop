import 'dart:math';

import 'package:flutter/material.dart';

import 'theme.dart';

/// Tahtadaki her kare: tek kocaman gözlü, yumuşak köşeli bir yaratık.
///
/// [look]: gözbebeğinin bakacağı yön (uzunluğu 0-1 arası; 0 = tam karşıya)
/// [blink]: 0 açık … 1 kapalı
/// [squint]: 0 normal … 1 tamamen kısılmış (ıkınma: kaşlar çatılır, gövde kızarır ve titrer)
void drawCreature(
  Canvas canvas,
  Rect cell,
  Color color, {
  Offset look = Offset.zero,
  double blink = 0,
  double squint = 0,
  bool diamond = false,
  bool drill = false,
  double t = 0,
  double alpha = 1,
}) {
  // Elmaslı kare yaratık değil: kareyi dolduran parlak elmas
  if (diamond) return drawGemCell(canvas, cell, t: t, alpha: alpha, squint: squint);
  final draw = switch (creatureStyle) {
    CreatureStyle.classic => _drawClassic,
    CreatureStyle.cute => _drawCute,
    CreatureStyle.cyber => _drawCyber,
  };
  draw(canvas, cell, color, look, blink, squint, diamond, drill, t, alpha);
}

/// Kareyi dolduran, kesik yüzeyli, parlayan elmas (elmaslı kare)
void drawGemCell(Canvas c, Rect cell, {double t = 0, double alpha = 1, double squint = 0}) {
  final cs = cell.width;
  final rect = _shaken(cell, cell, squint, t);
  final ctr = rect.center + Offset(0, cs * 0.02);
  final pulse = 0.55 + 0.45 * sin(t * 2 * pi).abs();
  // Parıltı
  c.drawCircle(
    ctr,
    cs * 0.5,
    Paint()
      ..color = AppColors.diamond.withValues(alpha: 0.5 * pulse * alpha)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, cs * 0.22),
  );
  // Taş geometrisi: üst düz yüzey (table), taç ve alt sivri kısım (pavilion)
  final w = cs * 0.86, top = ctr.dy - cs * 0.34, girdle = ctr.dy - cs * 0.08, bottom = ctr.dy + cs * 0.42;
  final l = ctr.dx - w / 2, r = ctr.dx + w / 2;
  final tl = ctr.dx - w * 0.27, tr = ctr.dx + w * 0.27;
  final outline = Path()
    ..moveTo(tl, top)
    ..lineTo(tr, top)
    ..lineTo(r, girdle)
    ..lineTo(ctr.dx, bottom)
    ..lineTo(l, girdle)
    ..close();
  final bounds = Rect.fromLTRB(l, top, r, bottom);
  c.drawPath(
    outline,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFFD9FDFF).withValues(alpha: alpha),
          AppColors.diamond.withValues(alpha: alpha),
          const Color(0xFF0A8FB2).withValues(alpha: alpha),
        ],
        stops: const [0, 0.45, 1],
      ).createShader(bounds),
  );
  // Yüzeyler: açık/koyu üçgenler
  void facet(List<Offset> pts, Color col) {
    c.drawPath(Path()..addPolygon(pts, true), Paint()..color = col.withValues(alpha: col.a * alpha));
  }

  final mid = ctr.dx;
  facet([Offset(tl, top), Offset(l, girdle), Offset(mid - w * 0.14, girdle)], Colors.white.withValues(alpha: 0.35));
  facet([Offset(tr, top), Offset(r, girdle), Offset(mid + w * 0.14, girdle)], const Color(0x33003344));
  facet([Offset(tl, top), Offset(tr, top), Offset(mid, girdle)], Colors.white.withValues(alpha: 0.28));
  facet([Offset(l, girdle), Offset(mid - w * 0.14, girdle), Offset(mid, bottom)], Colors.white.withValues(alpha: 0.18));
  facet([Offset(r, girdle), Offset(mid + w * 0.14, girdle), Offset(mid, bottom)], const Color(0x44003344));
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = cs * 0.025
    ..strokeJoin = StrokeJoin.round
    ..color = Colors.white.withValues(alpha: 0.75 * alpha);
  c.drawPath(outline, line);
  c.drawLine(Offset(l, girdle), Offset(r, girdle), line);
  for (final x in [tl, tr]) {
    c.drawLine(Offset(x, top), Offset(mid, girdle), line..strokeWidth = cs * 0.015);
  }
  for (final x in [mid - w * 0.14, mid + w * 0.14]) {
    c.drawLine(Offset(x, girdle), Offset(mid, bottom), line);
  }
  // Işıltı yıldızı: arada bir parlar
  final sp = (sin(t * 2 * pi + cell.left * 0.05) + 1) / 2;
  if (sp > 0.6) {
    final k = (sp - 0.6) / 0.4;
    final p = Offset(tl + cs * 0.02, top + cs * 0.06);
    final star = Paint()
      ..strokeWidth = cs * 0.03
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: k * alpha);
    c.drawLine(p - Offset(cs * 0.12 * k, 0), p + Offset(cs * 0.12 * k, 0), star);
    c.drawLine(p - Offset(0, cs * 0.12 * k), p + Offset(0, cs * 0.12 * k), star);
  }
}

/// Yaratıkların çizim tarzı
enum CreatureStyle { classic, cute, cyber }

CreatureStyle creatureStyle = CreatureStyle.cute;

void _drawClassic(
  Canvas canvas,
  Rect cell,
  Color color,
  Offset look,
  double blink,
  double squint,
  bool diamond,
  bool drill,
  double t,
  double alpha,
) {
  final cs = cell.width;
  var rect = cell.deflate(cs * 0.04);

  // Ikınma: hafif titreme + kızarma
  if (squint > 0) {
    final shake = cs * 0.05 * squint;
    rect = rect.shift(Offset(sin(t * 160 + cell.left) * shake, cos(t * 130 + cell.top) * shake * 0.6));
    color = Color.lerp(color, const Color(0xFFFF3B3B), 0.35 * squint)!;
  }
  if (drill) color = Color.lerp(AppColors.gold, Colors.white, 0.3)!;

  final rr = RRect.fromRectAndRadius(rect, Radius.circular(cs * 0.32));

  // Parıltılar (elmas: mavi, delici: altın)
  if (diamond || drill) {
    final glowColor = diamond ? AppColors.diamond : AppColors.gold;
    canvas.drawRRect(
      rr.inflate(cs * 0.06),
      Paint()
        ..color = glowColor.withValues(alpha: alpha * (0.35 + 0.35 * sin(t * 2 * pi * (drill ? 2 : 1)).abs()))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, cs * 0.22),
    );
  }

  // Gövde: üstten ışık alan yumuşak degrade + alt gölge
  canvas.drawRRect(
    rr,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(color, Colors.white, 0.28)!.withValues(alpha: alpha),
          color.withValues(alpha: alpha),
          Color.lerp(color, Colors.black, 0.3)!.withValues(alpha: alpha),
        ],
        stops: const [0, 0.55, 1],
      ).createShader(rect),
  );
  // Neon kenar çizgisi
  canvas.drawRRect(
    rr.deflate(cs * 0.015),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cs * 0.045
      ..color = Color.lerp(color, Colors.white, 0.55)!.withValues(alpha: 0.75 * alpha),
  );
  // Parlak yanak/ışık lekesi
  canvas.drawOval(
    Rect.fromCenter(center: rect.topLeft + Offset(cs * 0.24, cs * 0.18), width: cs * 0.22, height: cs * 0.12),
    Paint()..color = Colors.white.withValues(alpha: 0.25 * alpha),
  );

  // Göz
  final ec = rect.center + Offset(0, -cs * 0.02);
  final rs = cs * 0.27;
  final open = ((1 - blink) * (1 - 0.82 * squint)).clamp(0.0, 1.0);
  final dark = const Color(0xFF1B1530).withValues(alpha: alpha);

  if (open < 0.15) {
    // Kapalı göz: hafif kavisli çizgi
    final path = Path()
      ..moveTo(ec.dx - rs * 0.9, ec.dy)
      ..quadraticBezierTo(ec.dx, ec.dy + rs * 0.45, ec.dx + rs * 0.9, ec.dy);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cs * 0.07
        ..strokeCap = StrokeCap.round
        ..color = dark,
    );
  } else {
    final eye = Rect.fromCenter(center: ec, width: rs * 2, height: rs * 2 * open);
    canvas.drawOval(eye, Paint()..color = Colors.white.withValues(alpha: alpha));
    canvas.save();
    canvas.clipPath(Path()..addOval(eye));
    final l = look.distance > 1 ? look / look.distance : look;
    final pc = ec + l * rs * 0.5;
    final irisR = cs * 0.15;
    final iris = diamond ? AppColors.diamond : Color.lerp(color, Colors.black, 0.45)!;
    canvas.drawCircle(pc, irisR, Paint()..color = iris.withValues(alpha: alpha));
    canvas.drawCircle(pc, irisR * 0.55, Paint()..color = dark);
    canvas.drawCircle(
      pc + Offset(-irisR * 0.35, -irisR * 0.4),
      irisR * 0.28,
      Paint()..color = Colors.white.withValues(alpha: 0.9 * alpha),
    );
    canvas.restore();
    canvas.drawOval(
      eye,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cs * 0.035
        ..color = dark.withValues(alpha: 0.5 * alpha),
    );
  }

  // Ikınırken çatık kaşlar
  if (squint > 0.25) {
    final b = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cs * 0.07
      ..strokeCap = StrokeCap.round
      ..color = dark.withValues(alpha: alpha * ((squint - 0.25) / 0.75));
    final by = ec.dy - rs * 0.75;
    canvas.drawLine(Offset(ec.dx - rs, by - rs * 0.25), Offset(ec.dx - rs * 0.2, by + rs * 0.1), b);
    canvas.drawLine(Offset(ec.dx + rs, by - rs * 0.25), Offset(ec.dx + rs * 0.2, by + rs * 0.1), b);
  }

  if (diamond) drawDiamond(canvas, rect.topRight + Offset(-cs * 0.2, cs * 0.2), cs * 0.14, alpha: alpha);
  if (drill) {
    final c = Offset(rect.center.dx, rect.bottom - cs * 0.14);
    final s = cs * 0.1;
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - s, c.dy - s * 0.5)
        ..lineTo(c.dx, c.dy + s * 0.5)
        ..lineTo(c.dx + s, c.dy - s * 0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cs * 0.06
        ..strokeCap = StrokeCap.round
        ..color = dark,
    );
  }
}

// ───────────────────────── Ortak göz parçaları ─────────────────────────

const _ink = Color(0xFF0E0F12);

/// Elmas kesimi iris: camgöbeği, yıldız biçimli yüzeyler
void _diamondIris(Canvas c, Offset p, double r, double alpha) {
  c.drawCircle(
    p,
    r,
    Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFFB8FBFF), AppColors.diamond, Color(0xFF0B8FB0)],
        stops: [0, 0.55, 1],
      ).createShader(Rect.fromCircle(center: p, radius: r)),
  );
  final facet = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = r * 0.07
    ..color = Colors.white.withValues(alpha: 0.55 * alpha);
  for (var i = 0; i < 8; i++) {
    final a = i * pi / 4;
    final inner = p + Offset(cos(a), sin(a)) * r * 0.5;
    c.drawLine(inner, p + Offset(cos(a + pi / 8), sin(a + pi / 8)) * r * 0.98, facet);
    c.drawLine(inner, p + Offset(cos(a - pi / 8), sin(a - pi / 8)) * r * 0.98, facet);
  }
}

/// Renkli iris: merkezden dışa koyulaşan, ince ışınsal çizgili
void _colorIris(Canvas c, Offset p, double r, Color col, double alpha) {
  c.drawCircle(
    p,
    r,
    Paint()
      ..shader = RadialGradient(
        colors: [Color.lerp(col, Colors.white, 0.35)!, col, Color.lerp(col, Colors.black, 0.55)!],
        stops: const [0, 0.6, 1],
      ).createShader(Rect.fromCircle(center: p, radius: r)),
  );
  final ray = Paint()
    ..strokeWidth = r * 0.05
    ..color = Color.lerp(col, Colors.black, 0.5)!.withValues(alpha: 0.5 * alpha);
  for (var i = 0; i < 14; i++) {
    final d = Offset(cos(i * 2 * pi / 14), sin(i * 2 * pi / 14));
    c.drawLine(p + d * r * 0.5, p + d * r * 0.92, ray);
  }
}

/// Göz küresi + iris + gözbebeği + parlamalar. [open] 0 kapalı … 1 açık
void _eyeball(
  Canvas c,
  Offset ec,
  double rs,
  double open,
  Offset look,
  Color irisColor,
  bool diamond,
  double alpha, {
  Color white = const Color(0xFFF7F7F2),
  Color shade = const Color(0xFFB9BCC4),
}) {
  final eye = Rect.fromCenter(center: ec, width: rs * 2, height: rs * 2 * open);
  c.drawOval(
    eye,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.25, -0.35),
        radius: 0.95,
        colors: [
          white.withValues(alpha: alpha),
          shade.withValues(alpha: alpha),
        ],
      ).createShader(eye),
  );
  c.save();
  c.clipPath(Path()..addOval(eye));
  final l = look.distance > 1 ? look / look.distance : look;
  final pc = ec + l * rs * 0.42;
  final ir = rs * 0.56;
  if (diamond) {
    _diamondIris(c, pc, ir, alpha);
  } else {
    _colorIris(c, pc, ir, irisColor, alpha);
  }
  c.drawCircle(pc, ir * 0.46, Paint()..color = _ink.withValues(alpha: alpha));
  final hl = Paint()..color = Colors.white.withValues(alpha: 0.95 * alpha);
  c.drawCircle(pc + Offset(-ir * 0.32, -ir * 0.36), ir * 0.2, hl);
  c.drawCircle(pc + Offset(ir * 0.28, ir * 0.3), ir * 0.09, hl);
  // Üst kapağın göz küresine düşen gölgesi
  final top = Rect.fromLTWH(eye.left, eye.top, eye.width, eye.height * 0.35);
  c.drawRect(
    top,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.black.withValues(alpha: 0.28 * alpha),
          Colors.transparent,
        ],
      ).createShader(top),
  );
  c.restore();
}

void _closedLid(Canvas c, Offset ec, double rs, Color col, double cs) {
  c.drawPath(
    Path()
      ..moveTo(ec.dx - rs * 0.85, ec.dy)
      ..quadraticBezierTo(ec.dx, ec.dy + rs * 0.5, ec.dx + rs * 0.85, ec.dy),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cs * 0.06
      ..strokeCap = StrokeCap.round
      ..color = col,
  );
}

void _brows(Canvas c, Offset ec, double rs, double cs, double strength, Color col) {
  if (strength <= 0.25) return;
  final b = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = cs * 0.075
    ..strokeCap = StrokeCap.round
    ..color = col.withValues(alpha: col.a * (strength - 0.25) / 0.75);
  final by = ec.dy - rs * 0.95;
  c.drawLine(Offset(ec.dx - rs * 1.05, by - rs * 0.25), Offset(ec.dx - rs * 0.2, by + rs * 0.12), b);
  c.drawLine(Offset(ec.dx + rs * 1.05, by - rs * 0.25), Offset(ec.dx + rs * 0.2, by + rs * 0.12), b);
}

Rect _shaken(Rect rect, Rect cell, double squint, double t) {
  if (squint <= 0) return rect;
  final k = cell.width * 0.05 * squint;
  return rect.shift(Offset(sin(t * 160 + cell.left) * k, cos(t * 130 + cell.top) * k * 0.6));
}

void _drillMark(Canvas c, Rect rect, double cs, Color col) {
  final p = Offset(rect.center.dx, rect.bottom - cs * 0.1);
  final s = cs * 0.08;
  c.drawPath(
    Path()
      ..moveTo(p.dx - s, p.dy - s * 0.5)
      ..lineTo(p.dx, p.dy + s * 0.5)
      ..lineTo(p.dx + s, p.dy - s * 0.5),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cs * 0.05
      ..strokeCap = StrokeCap.round
      ..color = col,
  );
}

// ───────────────────────── A: Sevimli 3D (limon) ─────────────────────────

void _drawCute(
  Canvas canvas,
  Rect cell,
  Color color,
  Offset look,
  double blink,
  double squint,
  bool diamond,
  bool drill,
  double t,
  double alpha,
) {
  final cs = cell.width;
  final rect = _shaken(cell.deflate(cs * 0.035), cell, squint, t);
  if (drill) color = AppColors.drill;
  if (squint > 0) color = Color.lerp(color, const Color(0xFFFF4A3B), 0.3 * squint)!;
  final rr = RRect.fromRectAndRadius(rect, Radius.circular(cs * 0.22));

  if (diamond || drill) {
    canvas.drawRRect(
      rr.inflate(cs * 0.05),
      Paint()
        ..color = (diamond ? AppColors.diamond : Colors.white).withValues(
          alpha: alpha * (0.35 + 0.35 * sin(t * 2 * pi).abs()),
        )
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, cs * 0.2),
    );
  }
  // Gövde: üstten ışık, alttan gölge (yumuşak plastik)
  canvas.drawRRect(
    rr,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(color, Colors.white, 0.22)!.withValues(alpha: alpha),
          color.withValues(alpha: alpha),
          Color.lerp(color, Colors.black, 0.32)!.withValues(alpha: alpha),
        ],
        stops: const [0, 0.5, 1],
      ).createShader(rect),
  );
  // Üst-sol kenar parlaması
  canvas.drawRRect(
    rr.deflate(cs * 0.03),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cs * 0.035
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.5 * alpha),
          Colors.transparent,
        ],
      ).createShader(rect),
  );

  // Gövdeye gömülü göz yuvası (üstü koyu, altı açık: içe basık görünüm)
  final ec = rect.center + Offset(0, cs * 0.02);
  final socketR = cs * 0.33;
  canvas.drawCircle(
    ec,
    socketR,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(color, Colors.black, 0.45)!.withValues(alpha: alpha),
          Color.lerp(color, Colors.white, 0.25)!.withValues(alpha: alpha),
        ],
      ).createShader(Rect.fromCircle(center: ec, radius: socketR)),
  );
  final rs = cs * 0.28;
  final open = ((1 - blink) * (1 - 0.82 * squint)).clamp(0.0, 1.0);
  canvas.drawCircle(ec, rs, Paint()..color = Color.lerp(color, Colors.black, 0.1)!.withValues(alpha: alpha));
  if (open < 0.15) {
    _closedLid(canvas, ec, rs, _ink.withValues(alpha: alpha), cs);
  } else {
    _eyeball(canvas, ec, rs, open, look, Color.lerp(color, const Color(0xFF1A4D00), 0.55)!, diamond, alpha);
  }
  _brows(canvas, ec, rs, cs, squint, _ink.withValues(alpha: alpha));
  if (drill) _drillMark(canvas, rect, cs, _ink.withValues(alpha: alpha));
}

// ───────────────────────── B: Karanlık neon küp ─────────────────────────

void _drawCyber(
  Canvas canvas,
  Rect cell,
  Color color,
  Offset look,
  double blink,
  double squint,
  bool diamond,
  bool drill,
  double t,
  double alpha,
) {
  final cs = cell.width;
  final rect = _shaken(cell.deflate(cs * 0.04), cell, squint, t);
  var neon = drill ? AppColors.drill : color;
  if (squint > 0) neon = Color.lerp(neon, const Color(0xFFFF3B30), 0.45 * squint)!;
  final rr = RRect.fromRectAndRadius(rect, Radius.circular(cs * 0.17));

  // Neon dış parıltı (bulanıklık yerine geniş saydam çizgi: telefonda ucuz)
  final pulse = diamond ? 0.6 + 0.4 * sin(t * 2 * pi).abs() : 1.0;
  canvas.drawRRect(
    rr,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cs * 0.16
      ..color = (diamond ? AppColors.diamond : neon).withValues(alpha: 0.18 * alpha * pulse),
  );
  // Gövde: mat siyah metal
  canvas.drawRRect(
    rr,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFF34383A).withValues(alpha: alpha),
          const Color(0xFF16181A).withValues(alpha: alpha),
          const Color(0xFF070809).withValues(alpha: alpha),
        ],
        stops: const [0, 0.45, 1],
      ).createShader(rect),
  );
  // Neon kenar
  canvas.drawRRect(
    rr.deflate(cs * 0.02),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cs * 0.045
      ..color = neon.withValues(alpha: 0.95 * alpha),
  );
  // Ek yeri çizgileri: yanlarda ve altta kısa neon dikişler
  final seam = Paint()
    ..strokeWidth = cs * 0.04
    ..strokeCap = StrokeCap.round
    ..color = neon.withValues(alpha: 0.85 * alpha);
  final my = rect.center.dy + cs * 0.02;
  canvas.drawLine(Offset(rect.left + cs * 0.02, my), Offset(rect.left + cs * 0.13, my), seam);
  canvas.drawLine(Offset(rect.right - cs * 0.13, my), Offset(rect.right - cs * 0.02, my), seam);
  canvas.drawLine(
    Offset(rect.center.dx, rect.bottom - cs * 0.02),
    Offset(rect.center.dx, rect.bottom - cs * 0.1),
    seam,
  );

  // Metal halkalı göz yuvası
  final ec = rect.center + Offset(0, -cs * 0.01);
  final ringR = cs * 0.31;
  canvas.drawCircle(
    ec,
    ringR,
    Paint()
      ..shader = const SweepGradient(
        colors: [Color(0xFF8C9296), Color(0xFF2A2E31), Color(0xFFB9BEC2), Color(0xFF2A2E31), Color(0xFF8C9296)],
      ).createShader(Rect.fromCircle(center: ec, radius: ringR)),
  );
  final rs = cs * 0.255;
  canvas.drawCircle(ec, rs * 1.04, Paint()..color = const Color(0xFF050505).withValues(alpha: alpha));
  final open = ((1 - blink) * (1 - 0.8 * squint)).clamp(0.0, 1.0);
  if (open < 0.15) {
    _closedLid(canvas, ec, rs, neon.withValues(alpha: alpha), cs);
  } else {
    _eyeball(
      canvas,
      ec,
      rs,
      open,
      look,
      neon,
      diamond,
      alpha,
      white: const Color(0xFFF2EEEA),
      shade: const Color(0xFFC9A9A6), // kenarlarda hafif pembemsi: gerçekçi göz
    );
    // Siyah üst göz kapağı kenarı
    final lid = Rect.fromCenter(center: ec, width: rs * 2.1, height: rs * 2 * open + cs * 0.02);
    canvas.drawArc(
      lid,
      pi * 1.08,
      pi * 0.84,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cs * 0.05
        ..color = const Color(0xFF050505).withValues(alpha: alpha),
    );
  }
  _brows(canvas, ec, rs, cs, squint, neon.withValues(alpha: alpha));
  if (diamond) drawDiamond(canvas, rect.topRight + Offset(-cs * 0.17, cs * 0.17), cs * 0.11, alpha: alpha);
  if (drill) _drillMark(canvas, rect, cs, AppColors.drill.withValues(alpha: alpha));
}

/// Her karenin kendi ritmiyle göz kırpması (konuma göre sabit, birbirinden bağımsız)
double blinkAt(int x, int y, int nowMs) {
  final h = ((x * 73856093) ^ (y * 19349663)) & 0x7fffffff;
  final period = 2600 + h % 4200;
  final local = (nowMs + h) % period;
  const dur = 170;
  return local < dur ? sin(pi * local / dur) : 0;
}

/// Basit elmas simgesi
void drawDiamond(Canvas canvas, Offset c, double s, {double alpha = 1}) {
  final path = Path()
    ..moveTo(c.dx - s, c.dy - s * 0.35)
    ..lineTo(c.dx - s * 0.5, c.dy - s * 0.8)
    ..lineTo(c.dx + s * 0.5, c.dy - s * 0.8)
    ..lineTo(c.dx + s, c.dy - s * 0.35)
    ..lineTo(c.dx, c.dy + s)
    ..close();
  canvas.drawPath(path, Paint()..color = AppColors.diamond.withValues(alpha: alpha));
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withValues(alpha: 0.8 * alpha),
  );
}
