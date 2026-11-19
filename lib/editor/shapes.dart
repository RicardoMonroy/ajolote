import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../model/edit.dart';

/// Stroke-based shapes, drawn in the layer's local frame: box centred on the origin, unrotated.

Path _dashed(Path p, double dash, double gap) {
  final out = Path();
  for (final m in p.computeMetrics()) {
    for (var d = 0.0; d < m.length; d += dash + gap) {
      out.addPath(m.extractPath(d, math.min(d + dash, m.length)), Offset.zero);
    }
  }
  return out;
}

/// Regular polygon (or star when [inner] > 0) inscribed in [b], first corner pointing up.
Path _polygon(Rect b, int n, {double inner = 0}) {
  final count = inner > 0 ? n * 2 : n;
  final pts = [
    for (var i = 0; i < count; i++)
      () {
        final a = -math.pi / 2 + i * 2 * math.pi / count;
        final r = inner > 0 && i.isOdd ? inner : 1.0;
        return Offset(math.cos(a) * b.width / 2 * r, math.sin(a) * b.height / 2 * r);
      }(),
  ];
  return Path()..addPolygon(pts, true);
}

/// Pen stroke through [points] (0..1 in the box), smoothed with quadratic segments.
Path penPath(List<Offset> points, Rect b) {
  final pts = [for (final p in points) Offset(b.left + p.dx * b.width, b.top + p.dy * b.height)];
  final path = Path();
  if (pts.isEmpty) return path;
  path.moveTo(pts.first.dx, pts.first.dy);
  if (pts.length == 1) return path..lineTo(pts.first.dx + 0.01, pts.first.dy);
  for (var i = 1; i < pts.length - 1; i++) {
    final mid = (pts[i] + pts[i + 1]) / 2;
    path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
  }
  return path..lineTo(pts.last.dx, pts.last.dy);
}

/// Arrow head length for a line layer.
double headLength(Layer l) => math.min(l.strokeWidth * 4 + 6, l.rect.width / 2);

void paintShape(Canvas c, Layer l) {
  final b = Rect.fromCenter(center: Offset.zero, width: l.rect.width, height: l.rect.height);
  final color = Color(l.color);
  final sw = l.strokeWidth;
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = sw
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = color;
  final fill = l.fill == 0 ? null : (Paint()..color = Color(l.fill));

  // One translucent layer for the whole shape, so stroke over fill doesn't double the alpha.
  final translucent = l.opacity < 1;
  if (translucent) {
    c.saveLayer(b.inflate(sw * 6 + 8), Paint()..color = Color.fromRGBO(0, 0, 0, l.opacity.clamp(0, 1)));
  }

  void strokePath(Path p) => c.drawPath(l.dashed ? _dashed(p, sw * 3, sw * 2) : p, stroke);

  void closed(Path p) {
    if (fill != null) c.drawPath(p, fill);
    if (sw > 0) strokePath(p);
  }

  switch (l.kind) {
    case LayerKind.rect:
      closed(Path()..addRect(b));
    case LayerKind.ellipse:
      closed(Path()..addOval(b));
    case LayerKind.polygon:
      closed(_polygon(b, l.sides.clamp(3, 12)));
    case LayerKind.star:
      closed(_polygon(b, l.sides.clamp(3, 12), inner: 0.45));
    case LayerKind.pen:
      strokePath(penPath(l.points, b));
    case LayerKind.line:
      final hl = headLength(l);
      var x0 = b.left, x1 = b.right;
      // Shorten the shaft so the round cap doesn't poke past the arrow tip.
      if (l.headStart) x0 += hl * 0.8;
      if (l.headEnd) x1 -= hl * 0.8;
      if (x1 > x0) {
        strokePath(
          Path()
            ..moveTo(x0, 0)
            ..lineTo(x1, 0),
        );
      }
      final head = Paint()..color = color;
      void tip(double x, double dir) => c.drawPath(
        Path()
          ..moveTo(x, 0)
          ..lineTo(x - dir * hl, hl * 0.55)
          ..lineTo(x - dir * hl, -hl * 0.55)
          ..close(),
        head,
      );
      if (l.headEnd) tip(b.right, 1);
      if (l.headStart) tip(b.left, -1);
    case LayerKind.step:
      final d = math.min(b.width, b.height);
      c.drawCircle(Offset.zero, d / 2, Paint()..color = color);
      c.drawCircle(
        Offset.zero,
        d / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = d * 0.06
          ..color = const Color(0xFFFFFFFF),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${l.number}',
          style: TextStyle(
            fontSize: d * 0.55,
            fontWeight: FontWeight.bold,
            color: color.computeLuminance() > 0.5 ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
      tp.dispose();
    case LayerKind.text || LayerKind.blur || LayerKind.pixelate || LayerKind.image:
      break;
  }
  if (translucent) c.restore();
}
