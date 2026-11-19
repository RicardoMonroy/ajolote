import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/widgets.dart' show Matrix4;

/// Colour sliders, in shader uniform order (see shaders/adjust.frag). Range -1..1, sharpen 0..1.
const adjustments = <(String key, String label)>[
  ('exposure', 'Exposición'),
  ('brightness', 'Brillo'),
  ('contrast', 'Contraste'),
  ('highlights', 'Luces'),
  ('shadows', 'Sombras'),
  ('saturation', 'Saturación'),
  ('temperature', 'Temperatura'),
  ('tint', 'Tinte'),
  ('sharpen', 'Nitidez'),
];

/// Drawn by the painter over the cropped result, not in the shader.
const vignetteKey = 'vignette';

/// Filters are just adjustment presets: they stay editable afterwards.
const filterPresets = <String, Map<String, double>>{
  'Original': {},
  'Vívido': {'contrast': 0.15, 'saturation': 0.35, 'sharpen': 0.2},
  'Cálido': {'temperature': 0.4, 'saturation': 0.1},
  'Frío': {'temperature': -0.4, 'tint': -0.05},
  'Blanco y negro': {'saturation': -1, 'contrast': 0.15},
  'B/N dramático': {'saturation': -1, 'contrast': 0.45, 'shadows': -0.2, vignetteKey: 0.4},
  'Vintage': {'saturation': -0.3, 'temperature': 0.25, 'contrast': -0.15, 'brightness': 0.05, vignetteKey: 0.35},
  'Desvanecido': {'contrast': -0.3, 'shadows': 0.3, 'saturation': -0.2},
  'Dramático': {'contrast': 0.35, 'highlights': -0.3, 'shadows': -0.1, 'saturation': 0.1, vignetteKey: 0.3},
  'Luminoso': {'exposure': 0.15, 'shadows': 0.35, 'highlights': -0.2, 'saturation': 0.1},
};

enum LayerKind { text, blur, pixelate, line, rect, ellipse, polygon, star, pen, step, image }

/// Kinds drawn with stroke/fill style (the "Dibujar" tool).
const shapeKinds = {
  LayerKind.line,
  LayerKind.rect,
  LayerKind.ellipse,
  LayerKind.polygon,
  LayerKind.star,
  LayerKind.pen,
  LayerKind.step,
};

/// Degrees normalised to (-180, 180].
double normalizeDegrees(double d) {
  final r = d % 360;
  return r > 180 ? r - 360 : r;
}

/// Anything placed on the photo. Geometry is a box in oriented-image pixels: [rect] unrotated, turned by
/// [rotation] degrees around its centre, then mirrored locally by [mirrorX]/[mirrorY] (text never mirrors).
///
/// - line: segment from the box's left-middle to right-middle; [headStart]/[headEnd] draw arrow heads.
/// - pen: [points] normalised to the box (0..1), so resizing scales the stroke.
/// - polygon/star: [sides] corners/points. step: circle with [number].
class Layer {
  const Layer({
    required this.id,
    required this.kind,
    required this.rect,
    this.rotation = 0,
    this.mirrorX = false,
    this.mirrorY = false,
    this.strength = 0.5,
    this.text = '',
    this.color = 0xFFFFFFFF,
    this.outline = true,
    this.strokeWidth = 4,
    this.fill = 0,
    this.opacity = 1,
    this.dashed = false,
    this.headStart = false,
    this.headEnd = false,
    this.sides = 5,
    this.number = 1,
    this.points = const [],
    this.asset = '',
  });

  final String id;
  final LayerKind kind;
  final Rect rect;
  final double rotation; // degrees, clockwise
  final bool mirrorX, mirrorY;
  final double strength; // blur/pixelate 0..1
  final String text;
  final int color; // text colour / stroke colour
  final bool outline; // text outline
  final double strokeWidth; // image pixels
  final int fill; // ARGB, 0 = no fill
  final double opacity;
  final bool dashed;
  final bool headStart, headEnd;
  final int sides;
  final int number;
  final List<Offset> points;

  /// image: key of the picture in [History.images] (bytes kept beside the doc, like the matte).
  final String asset;

  bool get isShape => shapeKinds.contains(kind);

  Layer copyWith({
    String? id,
    Rect? rect,
    double? rotation,
    bool? mirrorX,
    bool? mirrorY,
    double? strength,
    String? text,
    int? color,
    bool? outline,
    double? strokeWidth,
    int? fill,
    double? opacity,
    bool? dashed,
    bool? headStart,
    bool? headEnd,
    int? sides,
    int? number,
    List<Offset>? points,
    String? asset,
  }) => Layer(
    id: id ?? this.id,
    kind: kind,
    rect: rect ?? this.rect,
    rotation: rotation ?? this.rotation,
    mirrorX: mirrorX ?? this.mirrorX,
    mirrorY: mirrorY ?? this.mirrorY,
    strength: strength ?? this.strength,
    text: text ?? this.text,
    color: color ?? this.color,
    outline: outline ?? this.outline,
    strokeWidth: strokeWidth ?? this.strokeWidth,
    fill: fill ?? this.fill,
    opacity: opacity ?? this.opacity,
    dashed: dashed ?? this.dashed,
    headStart: headStart ?? this.headStart,
    headEnd: headEnd ?? this.headEnd,
    sides: sides ?? this.sides,
    number: number ?? this.number,
    points: points ?? this.points,
    asset: asset ?? this.asset,
  );

  /// Same style as [style] (colour, stroke, fill, opacity, dash), keeping geometry and content.
  Layer withStyleOf(Layer style) => copyWith(
    color: style.color,
    strokeWidth: style.strokeWidth,
    fill: style.fill,
    opacity: style.opacity,
    dashed: style.dashed,
  );

  /// Line end points in oriented pixels (before local mirroring; mirroring swaps which end is which).
  (Offset, Offset) get ends {
    final a = rotation * math.pi / 180;
    final d = Offset(math.cos(a), math.sin(a)) * (rect.width / 2);
    return (rect.center - d, rect.center + d);
  }

  /// Line layer through [a] and [b] with box height [h].
  Layer withEnds(Offset a, Offset b, double h) {
    final d = b - a;
    return copyWith(
      rect: Rect.fromCenter(center: (a + b) / 2, width: d.distance, height: h),
      rotation: math.atan2(d.dy, d.dx) * 180 / math.pi,
      mirrorX: false,
      mirrorY: false,
    );
  }

  /// Axis-aligned bounds of the rotated box.
  Rect get bounds {
    final a = rotation * math.pi / 180;
    final c = math.cos(a).abs(), s = math.sin(a).abs();
    final w = rect.width * c + rect.height * s, h = rect.width * s + rect.height * c;
    return Rect.fromCenter(center: rect.center, width: w, height: h);
  }

  Map<String, Object> toJson() => {
    'id': id,
    'kind': kind.name,
    'rect': [rect.left, rect.top, rect.width, rect.height],
    'rotation': rotation,
    'mirrorX': mirrorX,
    'mirrorY': mirrorY,
    'strength': strength,
    'text': text,
    'color': color,
    'outline': outline,
    'strokeWidth': strokeWidth,
    'fill': fill,
    'opacity': opacity,
    'dashed': dashed,
    'headStart': headStart,
    'headEnd': headEnd,
    'sides': sides,
    'number': number,
    'points': [
      for (final p in points) ...[p.dx, p.dy],
    ],
    'asset': asset,
  };

  factory Layer.fromJson(Map<String, dynamic> j) {
    double n(String k, double d) => (j[k] as num?)?.toDouble() ?? d;
    final r = (j['rect'] as List).cast<num>();
    final pts = ((j['points'] as List?) ?? const []).cast<num>();
    return Layer(
      id: j['id'] as String,
      kind: LayerKind.values.byName(j['kind'] as String),
      rect: Rect.fromLTWH(r[0].toDouble(), r[1].toDouble(), r[2].toDouble(), r[3].toDouble()),
      rotation: n('rotation', 0),
      mirrorX: j['mirrorX'] as bool? ?? false,
      mirrorY: j['mirrorY'] as bool? ?? false,
      strength: n('strength', 0.5),
      text: j['text'] as String? ?? '',
      color: j['color'] as int? ?? 0xFFFFFFFF,
      outline: j['outline'] as bool? ?? true,
      strokeWidth: n('strokeWidth', 4),
      fill: j['fill'] as int? ?? 0,
      opacity: n('opacity', 1),
      dashed: j['dashed'] as bool? ?? false,
      headStart: j['headStart'] as bool? ?? false,
      headEnd: j['headEnd'] as bool? ?? false,
      sides: j['sides'] as int? ?? 5,
      number: j['number'] as int? ?? 1,
      points: [for (var i = 0; i + 1 < pts.length; i += 2) Offset(pts[i].toDouble(), pts[i + 1].toDouble())],
      asset: j['asset'] as String? ?? '',
    );
  }
}

/// Background removal sentinels for [Cutout.bg]; any other value is an ARGB colour.
const cutoutTransparent = 0, cutoutBlur = 1, cutoutImage = 2;

/// Refine brush stroke on the cutout matte, in source pixels. [keep] restores the subject, else erases.
class MaskStroke {
  const MaskStroke({required this.keep, required this.radius, required this.points});
  final bool keep;
  final double radius;
  final List<Offset> points;

  Map<String, Object> toJson() => {
    'keep': keep,
    'radius': radius,
    'points': [
      for (final p in points) ...[p.dx, p.dy],
    ],
  };

  factory MaskStroke.fromJson(Map<String, dynamic> j) {
    final n = (j['points'] as List).cast<num>();
    return MaskStroke(
      keep: j['keep'] as bool,
      radius: (j['radius'] as num).toDouble(),
      points: [for (var i = 0; i + 1 < n.length; i += 2) Offset(n[i].toDouble(), n[i + 1].toDouble())],
    );
  }
}

/// Background removed: the photo is masked by the AI matte plus [strokes] and drawn over [bg].
class Cutout {
  const Cutout({this.bg = cutoutTransparent, this.strokes = const []});
  final int bg;
  final List<MaskStroke> strokes;

  Cutout copyWith({int? bg, List<MaskStroke>? strokes}) => Cutout(bg: bg ?? this.bg, strokes: strokes ?? this.strokes);

  Map<String, Object> toJson() => {
    'bg': bg,
    'strokes': [for (final s in strokes) s.toJson()],
  };

  factory Cutout.fromJson(Map<String, dynamic> j) => Cutout(
    bg: j['bg'] as int? ?? cutoutTransparent,
    strokes: [for (final s in j['strokes'] as List? ?? const []) MaskStroke.fromJson(s as Map<String, dynamic>)],
  );
}

/// AI foreground matte: one alpha byte per pixel, at any scale of the source.
class Matte {
  const Matte(this.width, this.height, this.alpha);
  final int width, height;
  final Uint8List alpha;

  /// 8-byte header (width, height as little-endian u32) + alpha bytes.
  Uint8List toBytes() {
    final out = Uint8List(8 + alpha.length);
    ByteData.sublistView(out)
      ..setUint32(0, width, Endian.little)
      ..setUint32(4, height, Endian.little);
    out.setRange(8, out.length, alpha);
    return out;
  }

  factory Matte.fromBytes(Uint8List b) {
    final d = ByteData.sublistView(b);
    final w = d.getUint32(0, Endian.little), h = d.getUint32(4, Endian.little);
    if (b.length != 8 + w * h) throw const FormatException('Máscara dañada');
    return Matte(w, h, Uint8List.sublistView(b, 8));
  }
}

/// Non-destructive edit recipe. Pixels are never touched until export.
///
/// Geometry order (source -> output): 90° turns, flips, straighten (rotate around centre and zoom to
/// fill), crop, resize. "Oriented space" = after turns and flips; crop and layers live there.
class EditDoc {
  const EditDoc({
    this.quarterTurns = 0,
    this.flipH = false,
    this.flipV = false,
    this.angle = 0,
    this.crop,
    this.outputSize,
    this.frameAspect,
    this.frameColor = 0,
    this.adjust = const {},
    this.layers = const [],
    this.cutout,
  });

  final int quarterTurns; // clockwise, 0..3
  final bool flipH, flipV;
  final double angle; // straighten, degrees -45..45
  final Rect? crop; // oriented pixels; null = whole image
  final Size? outputSize; // null = frame (or crop) size

  /// Letterbox: output has this aspect (w/h) and the crop is fitted inside it, centred.
  final double? frameAspect;

  /// Letterbox background, ARGB; 0 = blurred copy of the photo.
  final int frameColor;
  final Map<String, double> adjust;
  final List<Layer> layers;

  /// Background removal; null = off.
  final Cutout? cutout;

  static const _unset = Object();

  EditDoc copyWith({
    int? quarterTurns,
    bool? flipH,
    bool? flipV,
    double? angle,
    Object? crop = _unset,
    Object? outputSize = _unset,
    Object? frameAspect = _unset,
    int? frameColor,
    Map<String, double>? adjust,
    List<Layer>? layers,
    Object? cutout = _unset,
  }) => EditDoc(
    quarterTurns: quarterTurns ?? this.quarterTurns,
    flipH: flipH ?? this.flipH,
    flipV: flipV ?? this.flipV,
    angle: angle ?? this.angle,
    crop: identical(crop, _unset) ? this.crop : crop as Rect?,
    outputSize: identical(outputSize, _unset) ? this.outputSize : outputSize as Size?,
    frameAspect: identical(frameAspect, _unset) ? this.frameAspect : (frameAspect as num?)?.toDouble(),
    frameColor: frameColor ?? this.frameColor,
    adjust: adjust ?? this.adjust,
    layers: layers ?? this.layers,
    cutout: identical(cutout, _unset) ? this.cutout : cutout as Cutout?,
  );

  double value(String key) => adjust[key] ?? 0;

  EditDoc withValue(String key, double v) => copyWith(adjust: {...adjust, key: v}..removeWhere((_, x) => x == 0));

  Size orientedSize(Size src) => quarterTurns.isOdd ? Size(src.height, src.width) : src;

  Rect cropRect(Size src) => crop ?? Offset.zero & orientedSize(src);

  /// Letterbox size in crop pixels (the crop itself when there is no frame).
  Size frameSize(Size src) {
    final c = cropRect(src).size, a = frameAspect;
    if (a == null) return c;
    return c.width / c.height > a ? Size(c.width, c.width / a) : Size(c.height * a, c.height);
  }

  /// Where the crop sits inside the frame.
  Offset contentOffset(Size src) {
    final f = frameSize(src), c = cropRect(src).size;
    return Offset((f.width - c.width) / 2, (f.height - c.height) / 2);
  }

  Size outSize(Size src) => outputSize ?? frameSize(src);

  /// Zoom applied after straightening so the rotated image still covers the oriented frame.
  double fillScale(Size src) {
    final o = orientedSize(src);
    final a = angle.abs() * math.pi / 180;
    final c = math.cos(a), s = math.sin(a);
    return math.max((o.width * c + o.height * s) / o.width, (o.width * s + o.height * c) / o.height);
  }

  /// Maps source pixels to oriented pixels (turns, flips, straighten + fill zoom).
  Matrix4 sourceToOriented(Size src) {
    final o = orientedSize(src), f = fillScale(src);
    return Matrix4.identity()
      ..translateByDouble(o.width / 2, o.height / 2, 0, 1)
      ..rotateZ(angle * math.pi / 180)
      ..scaleByDouble(f, f, 1, 1)
      ..scaleByDouble(flipH ? -1 : 1, flipV ? -1 : 1, 1, 1)
      ..rotateZ(quarterTurns * math.pi / 2)
      ..translateByDouble(-src.width / 2, -src.height / 2, 0, 1);
  }

  /// Rotate 90° (clockwise when [cw]); crop and layers follow the image.
  EditDoc rotated(Size src, {required bool cw}) {
    final o = orientedSize(src);
    Rect map(Rect r) => cw
        ? Rect.fromLTRB(o.height - r.bottom, r.left, o.height - r.top, r.right)
        : Rect.fromLTRB(r.top, o.width - r.right, r.bottom, o.width - r.left);
    return copyWith(
      quarterTurns: (quarterTurns + (cw ? 1 : 3)) % 4,
      // A flip before a 90° turn equals the other-axis flip after it.
      flipH: flipV,
      flipV: flipH,
      crop: crop == null ? null : map(crop!),
      // A letterbox keeps its preset size; a plain resize turns with the photo.
      outputSize: frameAspect == null ? outputSize?.flipped : outputSize,
      // Layers keep their size and turn with the photo.
      layers: [
        for (final l in layers)
          l.copyWith(
            rect: Rect.fromCenter(
              center: map(l.rect.center & Size.zero).topLeft,
              width: l.rect.width,
              height: l.rect.height,
            ),
            rotation: normalizeDegrees(l.rotation + (cw ? 90 : -90)),
          ),
      ],
    );
  }

  EditDoc flipped(Size src, {required bool horizontal}) {
    final o = orientedSize(src);
    Rect map(Rect r) => horizontal
        ? Rect.fromLTRB(o.width - r.right, r.top, o.width - r.left, r.bottom)
        : Rect.fromLTRB(r.left, o.height - r.bottom, r.right, o.height - r.top);
    return copyWith(
      flipH: horizontal ? !flipH : flipH,
      flipV: horizontal ? flipV : !flipV,
      angle: -angle, // mirrored straighten keeps the horizon level
      crop: crop == null ? null : map(crop!),
      // Mirror = negate the angle and mirror the shape locally.
      layers: [
        for (final l in layers)
          l.copyWith(
            rect: Rect.fromCenter(
              center: map(l.rect.center & Size.zero).topLeft,
              width: l.rect.width,
              height: l.rect.height,
            ),
            rotation: normalizeDegrees(-l.rotation),
            mirrorX: horizontal ? !l.mirrorX : l.mirrorX,
            mirrorY: horizontal ? l.mirrorY : !l.mirrorY,
          ),
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'quarterTurns': quarterTurns,
    'flipH': flipH,
    'flipV': flipV,
    'angle': angle,
    'crop': crop == null ? null : [crop!.left, crop!.top, crop!.width, crop!.height],
    'outputSize': outputSize == null ? null : [outputSize!.width, outputSize!.height],
    'frameAspect': frameAspect,
    'frameColor': frameColor,
    'adjust': adjust,
    'layers': [for (final l in layers) l.toJson()],
    'cutout': cutout?.toJson(),
  };

  factory EditDoc.fromJson(Map<String, dynamic> j) {
    List<double>? nums(Object? v) => (v as List?)?.cast<num>().map((e) => e.toDouble()).toList();
    final c = nums(j['crop']), o = nums(j['outputSize']);
    return EditDoc(
      quarterTurns: j['quarterTurns'] as int,
      flipH: j['flipH'] as bool,
      flipV: j['flipV'] as bool,
      angle: (j['angle'] as num).toDouble(),
      crop: c == null ? null : Rect.fromLTWH(c[0], c[1], c[2], c[3]),
      outputSize: o == null ? null : Size(o[0], o[1]),
      frameAspect: (j['frameAspect'] as num?)?.toDouble(),
      frameColor: j['frameColor'] as int? ?? 0,
      adjust: (j['adjust'] as Map).map((k, v) => MapEntry(k as String, (v as num).toDouble())),
      layers: [for (final l in j['layers'] as List) Layer.fromJson(l as Map<String, dynamic>)],
      cutout: j['cutout'] == null ? null : Cutout.fromJson(j['cutout'] as Map<String, dynamic>),
    );
  }
}

/// Undo/redo over immutable docs. [preview] replaces the current state without a history entry
/// (slider drags); [commit] records it.
class History {
  History([EditDoc initial = const EditDoc()]) : _states = [initial];

  final List<EditDoc> _states;

  /// Raster data the docs refer to; computed or picked once per photo, not undoable.
  Matte? matte;
  Uint8List? background;

  /// Pictures of image layers, by [Layer.asset].
  final images = <String, Uint8List>{};
  int _i = 0;
  EditDoc? _preview;

  EditDoc get doc => _preview ?? _states[_i];

  /// Doc as last saved (or as opened): changes after it are unsaved.
  late EditDoc saved = _states.first;
  bool get dirty => !identical(doc, saved);
  bool get canUndo => _i > 0 || _preview != null;
  bool get canRedo => _i < _states.length - 1;

  void preview(EditDoc d) => _preview = d;

  void commit([EditDoc? d]) {
    final next = d ?? _preview;
    _preview = null;
    if (next == null || identical(next, _states[_i])) return;
    _states.removeRange(_i + 1, _states.length);
    _states.add(next);
    _i++;
  }

  void undo() {
    if (_preview != null) {
      _preview = null;
    } else if (_i > 0) {
      _i--;
    }
  }

  void redo() {
    _preview = null;
    if (canRedo) _i++;
  }
}
