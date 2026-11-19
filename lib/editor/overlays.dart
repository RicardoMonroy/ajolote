import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../model/edit.dart';
import 'render.dart';
import 'ui_mode.dart';

/// Largest rect with [aspect] (w/h) centred in [frame].
Rect centeredAspect(Size frame, double aspect) {
  var w = frame.width, h = w / aspect;
  if (h > frame.height) {
    h = frame.height;
    w = h * aspect;
  }
  return Rect.fromCenter(center: frame.center(Offset.zero), width: w, height: h);
}

enum CropHandle { tl, tr, bl, br, l, r, t, b, move }

/// Resize [start] by dragging [h] by [d], inside [frame]. With [aspect], only corners resize
/// and the opposite corner stays anchored.
Rect resizeCrop(Rect start, CropHandle h, Offset d, Size frame, double? aspect, double minSide) {
  if (h == CropHandle.move) {
    final dx = d.dx.clamp(-start.left, frame.width - start.right);
    final dy = d.dy.clamp(-start.top, frame.height - start.bottom);
    return start.shift(Offset(dx, dy));
  }
  var l = start.left, t = start.top, r = start.right, b = start.bottom;
  if (const [CropHandle.tl, CropHandle.bl, CropHandle.l].contains(h)) l = (l + d.dx).clamp(0, r - minSide);
  if (const [CropHandle.tr, CropHandle.br, CropHandle.r].contains(h)) r = (r + d.dx).clamp(l + minSide, frame.width);
  if (const [CropHandle.tl, CropHandle.tr, CropHandle.t].contains(h)) t = (t + d.dy).clamp(0, b - minSide);
  if (const [CropHandle.bl, CropHandle.br, CropHandle.b].contains(h)) b = (b + d.dy).clamp(t + minSide, frame.height);
  if (aspect != null) {
    var w = r - l, hh = b - t;
    if (w / hh > aspect) {
      w = hh * aspect;
    } else {
      hh = w / aspect;
    }
    final left = h == CropHandle.tl || h == CropHandle.bl, top = h == CropHandle.tl || h == CropHandle.tr;
    (l, r) = left ? (r - w, r) : (l, l + w);
    (t, b) = top ? (b - hh, b) : (t, t + hh);
  }
  return Rect.fromLTRB(l, t, r, b);
}

/// Crop rectangle editor drawn over the whole oriented frame (child-local = oriented pixels).
class CropOverlay extends StatefulWidget {
  const CropOverlay({
    super.key,
    required this.frame,
    required this.crop,
    required this.aspect,
    required this.viewScale,
    required this.onChanged,
    required this.onEnd,
  });

  final Size frame;
  final Rect crop;
  final double? aspect;
  final double viewScale;
  final ValueChanged<Rect> onChanged;
  final VoidCallback onEnd;

  @override
  State<CropOverlay> createState() => _CropOverlayState();
}

class _CropOverlayState extends State<CropOverlay> {
  CropHandle? _handle;
  Rect _start = Rect.zero;
  Offset _origin = Offset.zero;

  CropHandle? _hit(Offset p) {
    final c = widget.crop, tol = touchTarget / widget.viewScale;
    bool near(Offset q) => (p - q).distance <= tol;
    if (near(c.topLeft)) return CropHandle.tl;
    if (near(c.topRight)) return CropHandle.tr;
    if (near(c.bottomLeft)) return CropHandle.bl;
    if (near(c.bottomRight)) return CropHandle.br;
    if (widget.aspect == null) {
      final inY = p.dy > c.top && p.dy < c.bottom, inX = p.dx > c.left && p.dx < c.right;
      if (inY && (p.dx - c.left).abs() <= tol) return CropHandle.l;
      if (inY && (p.dx - c.right).abs() <= tol) return CropHandle.r;
      if (inX && (p.dy - c.top).abs() <= tol) return CropHandle.t;
      if (inX && (p.dy - c.bottom).abs() <= tol) return CropHandle.b;
    }
    return c.contains(p) ? CropHandle.move : null;
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onPanStart: (d) {
      _handle = _hit(d.localPosition);
      _start = widget.crop;
      _origin = d.localPosition;
    },
    onPanUpdate: (d) {
      final h = _handle;
      if (h == null) return;
      final minSide = math.min(16.0, math.min(widget.frame.width, widget.frame.height));
      widget.onChanged(resizeCrop(_start, h, d.localPosition - _origin, widget.frame, widget.aspect, minSide));
    },
    onPanEnd: (_) {
      if (_handle != null) widget.onEnd();
      _handle = null;
    },
    child: CustomPaint(
      size: widget.frame,
      painter: _CropPainter(widget.crop, widget.viewScale, Theme.of(context).colorScheme.primary),
    ),
  );
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.crop, this.viewScale, this.accent);
  final Rect crop;
  final double viewScale;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final px = 1 / viewScale; // one screen pixel
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(crop)),
      Paint()..color = Colors.black54,
    );
    final thin = Paint()
      ..color = Colors.white70
      ..strokeWidth = px;
    for (var i = 1; i < 3; i++) {
      final x = crop.left + crop.width * i / 3, y = crop.top + crop.height * i / 3;
      canvas.drawLine(Offset(x, crop.top), Offset(x, crop.bottom), thin);
      canvas.drawLine(Offset(crop.left, y), Offset(crop.right, y), thin);
    }
    canvas.drawRect(
      crop,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * px
        ..color = Colors.white,
    );
    final corner = Paint()
      ..color = accent
      ..strokeWidth = 4 * px
      ..strokeCap = StrokeCap.square;
    final len = math.min(20 * px, math.min(crop.width, crop.height) / 3);
    for (final (p, sx, sy) in [
      (crop.topLeft, 1.0, 1.0),
      (crop.topRight, -1.0, 1.0),
      (crop.bottomLeft, 1.0, -1.0),
      (crop.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawLine(p, p + Offset(len * sx, 0), corner);
      canvas.drawLine(p, p + Offset(0, len * sy), corner);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.crop != crop || old.viewScale != viewScale;
}

/// Rect for [l] resized to [w]x[h] keeping its local top-left corner fixed on the photo.
Rect anchoredResize(Layer l, double w, double h) {
  final a = l.rotation * math.pi / 180;
  Offset rot(Offset v) => Offset(v.dx * math.cos(a) - v.dy * math.sin(a), v.dx * math.sin(a) + v.dy * math.cos(a));
  final tl = l.rect.center + rot(Offset(-l.rect.width / 2, -l.rect.height / 2));
  return Rect.fromCenter(center: tl + rot(Offset(w / 2, h / 2)), width: w, height: h);
}

/// Box for a text layer: width follows the text at the box height.
Rect fitTextRect(Layer l) {
  final tp = layoutText(l);
  final r = anchoredResize(l, tp.width, l.rect.height);
  tp.dispose();
  return r;
}

Offset _rot(Offset v, double deg) {
  final a = deg * math.pi / 180;
  return Offset(v.dx * math.cos(a) - v.dy * math.sin(a), v.dx * math.sin(a) + v.dy * math.cos(a));
}

/// Snap [deg] to a multiple of 45° when within 4°.
double snapAngle(double deg) {
  final s = (deg / 45).roundToDouble() * 45;
  return normalizeDegrees((deg - s).abs() < 4 ? s : deg);
}

/// Selection with move, resize, rotate and line-end handles. Child-local = crop-relative oriented pixels.
class LayerOverlay extends StatefulWidget {
  const LayerOverlay({
    super.key,
    required this.layers,
    required this.cropOrigin,
    required this.selectedId,
    required this.viewScale,
    required this.onSelect,
    required this.onChanged,
    required this.onEnd,
  });

  final List<Layer> layers;
  final Offset cropOrigin;
  final String? selectedId;
  final double viewScale;
  final ValueChanged<String?> onSelect;
  final ValueChanged<Layer> onChanged;
  final VoidCallback onEnd;

  @override
  State<LayerOverlay> createState() => _LayerOverlayState();
}

class _LayerOverlayState extends State<LayerOverlay> {
  final _key = GlobalKey();
  Offset _origin = Offset.zero; // pointer at drag start, global
  Layer? _start;
  double _startPointerAngle = 0;

  double get _vs => widget.viewScale;
  Offset _scene(Offset global) => (global - _origin) / _vs; // drag delta in image pixels

  /// Global position of an oriented-image point.
  Offset _global(Offset p) {
    final box = _key.currentContext!.findRenderObject() as RenderBox;
    return box.localToGlobal(p - widget.cropOrigin);
  }

  void _begin(DragStartDetails d, Layer l) {
    widget.onSelect(l.id);
    _origin = d.globalPosition;
    _start = l;
  }

  void _end(DragEndDetails _) {
    if (_start != null) widget.onEnd();
    _start = null;
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final sel = widget.layers.where((l) => l.id == widget.selectedId).firstOrNull;
    return Stack(
      key: _key,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: GestureDetector(onTap: () => widget.onSelect(null))),
        for (final l in widget.layers) _body(l, accent),
        if (sel != null) ..._handles(sel, accent),
      ],
    );
  }

  /// Rotated hit box: tap selects, drag moves.
  Widget _body(Layer l, Color accent) {
    final selected = l.id == widget.selectedId;
    final minHit = touchTarget / _vs;
    final w = math.max(l.rect.width, minHit), h = math.max(l.rect.height, minHit);
    final c = l.rect.center - widget.cropOrigin;
    return Positioned(
      left: c.dx - w / 2,
      top: c.dy - h / 2,
      width: w,
      height: h,
      child: Transform.rotate(
        angle: l.rotation * math.pi / 180,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSelect(l.id),
          onPanStart: (d) => _begin(d, l),
          onPanUpdate: (d) => widget.onChanged(l.copyWith(rect: _start!.rect.shift(_scene(d.globalPosition)))),
          onPanEnd: _end,
          child: l.kind == LayerKind.line
              ? const SizedBox.expand()
              : DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: selected ? accent : Colors.white38, width: (selected ? 2 : 1) / _vs),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _dot(Offset p, Color fill, String tooltip, GestureDragStartCallback start, GestureDragUpdateCallback update) {
    final r = (simpleUi ? 12 : 9) / _vs;
    final hit = math.max(r * 3.2, touchTarget / _vs); // finger-sized grab area on Android
    final local = p - widget.cropOrigin;
    return Positioned(
      left: local.dx - hit / 2,
      top: local.dy - hit / 2,
      width: hit,
      height: hit,
      child: Tooltip(
        message: tooltip,
        waitDuration: const Duration(seconds: 1),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: start,
          onPanUpdate: update,
          onPanEnd: _end,
          child: Center(
            child: Container(
              width: r * 2,
              height: r * 2,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5 / _vs),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _handles(Layer l, Color accent) {
    if (l.kind == LayerKind.line) {
      final (a, b) = l.ends;
      final h = l.rect.height;
      return [
        _dot(a, accent, 'Mover extremo', (d) => _begin(d, l), (d) {
          final (_, sb) = _start!.ends;
          final (sa, _) = _start!.ends;
          widget.onChanged(_start!.withEnds(sa + _scene(d.globalPosition), sb, h).copyWith(mirrorX: _start!.mirrorX));
        }),
        _dot(b, accent, 'Mover extremo', (d) => _begin(d, l), (d) {
          final (sa, sb) = _start!.ends;
          widget.onChanged(_start!.withEnds(sa, sb + _scene(d.globalPosition), h).copyWith(mirrorX: _start!.mirrorX));
        }),
      ];
    }
    final c = l.rect.center;
    final corner = c + _rot(Offset(l.rect.width / 2, l.rect.height / 2), l.rotation);
    final top = c + _rot(Offset(0, -l.rect.height / 2 - (simpleUi ? 44 : 28) / _vs), l.rotation);
    return [
      _dot(corner, accent, 'Cambiar tamaño', (d) => _begin(d, l), (d) {
        final s = _start!;
        final local = _rot(_scene(d.globalPosition), -s.rotation);
        final minSide = 8.0;
        var w = math.max(minSide, s.rect.width + local.dx), h = math.max(minSide, s.rect.height + local.dy);
        if (s.kind == LayerKind.step) w = h = math.max(w, h);
        if (s.kind == LayerKind.image) {
          // Pictures keep their aspect.
          final k = math.max(w / s.rect.width, h / s.rect.height);
          (w, h) = (s.rect.width * k, s.rect.height * k);
        }
        if (s.kind == LayerKind.text) {
          final t = s.copyWith(rect: anchoredResize(s, s.rect.width, h));
          return widget.onChanged(t.copyWith(rect: fitTextRect(t)));
        }
        widget.onChanged(s.copyWith(rect: anchoredResize(s, w, h)));
      }),
      _dot(
        top,
        Colors.white,
        'Girar (se ajusta cada 45°)',
        (d) {
          _begin(d, l);
          final v = d.globalPosition - _global(l.rect.center);
          _startPointerAngle = math.atan2(v.dy, v.dx) * 180 / math.pi;
        },
        (d) {
          final s = _start!;
          final v = d.globalPosition - _global(s.rect.center);
          final deg = math.atan2(v.dy, v.dx) * 180 / math.pi - _startPointerAngle + s.rotation;
          widget.onChanged(s.copyWith(rotation: snapAngle(deg)));
        },
      ),
    ];
  }
}

/// Drag on the photo to create a [template]-styled layer of its kind. Child-local = crop-relative pixels.
class DrawOverlay extends StatefulWidget {
  const DrawOverlay({
    super.key,
    required this.template,
    required this.cropOrigin,
    required this.onPreview,
    required this.onEnd,
    required this.onCancel,
  });

  /// Kind, style and defaults of the layer to create; its rect size is the default size for steps.
  final Layer template;
  final Offset cropOrigin;
  final ValueChanged<Layer> onPreview;
  final VoidCallback onEnd;
  final VoidCallback onCancel;

  @override
  State<DrawOverlay> createState() => _DrawOverlayState();
}

class _DrawOverlayState extends State<DrawOverlay> {
  Offset _p0 = Offset.zero;
  final _pts = <Offset>[];
  Layer? _layer;

  Layer _make(Offset p) {
    final t = widget.template;
    final id = _layer?.id ?? DateTime.now().microsecondsSinceEpoch.toString();
    switch (t.kind) {
      case LayerKind.line:
        return t.copyWith(id: id).withEnds(_p0, p, math.max(t.strokeWidth, 1));
      case LayerKind.pen:
        final b = _pts.fold<Rect>(
          Rect.fromPoints(_pts.first, _pts.first),
          (r, q) => r.expandToInclude(Rect.fromPoints(q, q)),
        );
        final w = math.max(b.width, 1.0), h = math.max(b.height, 1.0);
        return t.copyWith(
          id: id,
          rect: Rect.fromLTWH(b.left, b.top, w, h),
          points: [for (final q in _pts) Offset((q.dx - b.left) / w, (q.dy - b.top) / h)],
        );
      case LayerKind.step:
        return t.copyWith(
          id: id,
          rect: Rect.fromCenter(center: p, width: t.rect.width, height: t.rect.width),
        );
      default:
        return t.copyWith(id: id, rect: Rect.fromPoints(_p0, p));
    }
  }

  void _update(Offset local) {
    final p = local + widget.cropOrigin;
    if (widget.template.kind == LayerKind.pen) _pts.add(p);
    _layer = _make(p);
    widget.onPreview(_layer!);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapUp: (d) {
      if (widget.template.kind != LayerKind.step) return;
      _p0 = d.localPosition + widget.cropOrigin;
      _layer = null;
      _update(d.localPosition);
      widget.onEnd();
      _layer = null;
    },
    onPanStart: (d) {
      _p0 = d.localPosition + widget.cropOrigin;
      _pts.clear();
      _layer = null;
      _update(d.localPosition);
    },
    onPanUpdate: (d) => _update(d.localPosition),
    onPanEnd: (_) {
      final l = _layer;
      final tiny =
          l == null ||
          (l.kind == LayerKind.line && l.rect.width < 2) ||
          (l.kind != LayerKind.pen &&
              l.kind != LayerKind.line &&
              l.kind != LayerKind.step &&
              (l.rect.width < 2 || l.rect.height < 2));
      tiny ? widget.onCancel() : widget.onEnd();
      _layer = null;
    },
    child: const SizedBox.expand(),
  );
}

/// Paints the cutout matte: drag (or tap) to erase or restore. Shows the brush as a ring.
class BrushOverlay extends StatefulWidget {
  const BrushOverlay({
    super.key,
    required this.toSource,
    required this.radius,
    required this.viewScale,
    required this.onStart,
    required this.onPoints,
    required this.onEnd,
  });

  /// Overlay-local position to source pixels.
  final Offset Function(Offset local) toSource;

  /// Brush radius in overlay (canvas) pixels.
  final double radius;
  final double viewScale;
  final VoidCallback onStart;
  final ValueChanged<List<Offset>> onPoints;
  final ValueChanged<List<Offset>> onEnd;

  @override
  State<BrushOverlay> createState() => _BrushOverlayState();
}

class _BrushOverlayState extends State<BrushOverlay> {
  final _pts = <Offset>[];
  Offset? _cursor;

  void _start(Offset local) {
    _pts
      ..clear()
      ..add(widget.toSource(local));
    widget.onStart();
    widget.onPoints(_pts);
  }

  void _move(Offset local) {
    setState(() => _cursor = local);
    _pts.add(widget.toSource(local));
    widget.onPoints(_pts);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.precise,
    onHover: (e) => setState(() => _cursor = e.localPosition),
    onExit: (_) => setState(() => _cursor = null),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        _start(d.localPosition);
        widget.onEnd(_pts);
      },
      onPanStart: (d) => _start(d.localPosition),
      onPanUpdate: (d) => _move(d.localPosition),
      onPanEnd: (_) => widget.onEnd(_pts),
      child: CustomPaint(
        painter: _RingPainter(_cursor, widget.radius, widget.viewScale),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.at, this.radius, this.viewScale);
  final Offset? at;
  final double radius, viewScale;

  @override
  void paint(Canvas c, Size size) {
    final p = at;
    if (p == null) return;
    // Dark + light ring: visible on any photo.
    for (final (col, w) in [(const Color(0x99000000), 3.0), (const Color(0xFFFFFFFF), 1.5)]) {
      c.drawCircle(
        p,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w / viewScale
          ..color = col,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.at != at || old.radius != radius || old.viewScale != viewScale;
}
