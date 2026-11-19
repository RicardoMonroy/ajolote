import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../model/edit.dart';
import 'shapes.dart';

/// Max side of the on-screen proxy; export always uses the full image.
const previewMaxSide = 2048;

ui.FragmentProgram? _program;
Future<void> loadShaders() async => _program ??= await ui.FragmentProgram.fromAsset('shaders/adjust.frag');

ui.Image _draw(int w, int h, void Function(Canvas c) paint) {
  final rec = ui.PictureRecorder();
  paint(Canvas(rec));
  final pic = rec.endRecording();
  final img = pic.toImageSync(w, h);
  pic.dispose();
  return img;
}

/// [img] scaled so its longest side is at most [maxSide] (same image if already small).
ui.Image downscale(ui.Image img, int maxSide) {
  final s = maxSide / math.max(img.width, img.height);
  if (s >= 1) return img.clone();
  final w = math.max(1, (img.width * s).round()), h = math.max(1, (img.height * s).round());
  return _draw(w, h, (c) {
    c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
  });
}

/// Colour-adjusted base image plus lazily built blurred/pixelated versions for region layers.
/// Everything is rendered offscreen with identity transforms so preview and export match.
class RenderSources {
  RenderSources._(this.adjusted, this.srcSize);

  /// [base] is the original or its proxy; [srcSize] is always the original size in pixels.
  factory RenderSources.build(ui.Image base, Size srcSize, Map<String, double> adjust) {
    final w = base.width, h = base.height;
    final shader = _program!.fragmentShader()
      ..setFloat(0, w.toDouble())
      ..setFloat(1, h.toDouble());
    for (var i = 0; i < adjustments.length; i++) {
      shader.setFloat(2 + i, adjust[adjustments[i].$1] ?? 0);
    }
    shader.setImageSampler(0, base);
    final adjusted = _draw(
      w,
      h,
      (c) => c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..shader = shader),
    );
    shader.dispose();
    return RenderSources._(adjusted, srcSize);
  }

  final ui.Image adjusted;
  final Size srcSize;

  /// Background removal inputs; owned by the caller, never disposed here.
  ui.Image? matte, background;

  /// Pictures of image layers by [Layer.asset]; owned by the caller.
  Map<String, ui.Image> images = const {};
  final _blurred = <double, ui.Image>{};
  final _pixelated = <double, ui.Image>{};

  double get _maxSide => math.max(adjusted.width, adjusted.height).toDouble();

  ui.Image blurred(double strength) => _blurred.putIfAbsent(strength, () {
    final sigma = (0.002 + strength * 0.02) * _maxSide;
    return _draw(adjusted.width, adjusted.height, (c) {
      c.drawImage(
        adjusted,
        Offset.zero,
        Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
      );
    });
  });

  /// Tiny image; drawn scaled up with FilterQuality.none it gives the blocks.
  ui.Image pixelated(double strength) => _pixelated.putIfAbsent(strength, () {
    final blocksOnLongSide = (80 - strength * 72).roundToDouble(); // 80 (fine) .. 8 (coarse)
    final s = blocksOnLongSide / _maxSide;
    final w = math.max(1, (adjusted.width * s).round()), h = math.max(1, (adjusted.height * s).round());
    return _draw(w, h, (c) {
      c.drawImageRect(
        adjusted,
        Rect.fromLTWH(0, 0, adjusted.width.toDouble(), adjusted.height.toDouble()),
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
    });
  });

  void dispose() {
    adjusted.dispose();
    for (final i in [..._blurred.values, ..._pixelated.values]) {
      i.dispose();
    }
  }
}

/// Text layer layout: font size follows the box height, the box width follows the text.
TextPainter layoutText(Layer l) {
  final lines = '\n'.allMatches(l.text).length + 1;
  final size = l.rect.height / lines / 1.2;
  TextSpan span(Paint? fg) => TextSpan(
    text: l.text.isEmpty ? ' ' : l.text,
    style: TextStyle(
      fontSize: size,
      height: 1.2,
      fontWeight: FontWeight.bold,
      foreground: fg ?? (Paint()..color = Color(l.color)),
    ),
  );
  return TextPainter(text: span(null), textDirection: TextDirection.ltr)..layout();
}

/// Text in the layer's local frame (box centred on the origin).
void _paintText(Canvas c, Layer l) {
  final fill = layoutText(l);
  if (l.outline) {
    final fontSize = fill.text!.style!.fontSize!;
    final dark = Color(l.color).computeLuminance() > 0.5;
    final stroke = TextPainter(
      text: TextSpan(
        text: (fill.text as TextSpan).text,
        style: fill.text!.style!.copyWith(
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = fontSize * 0.12
            ..strokeJoin = StrokeJoin.round
            ..color = dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    stroke.paint(c, Offset(-l.rect.width / 2, -l.rect.height / 2));
    stroke.dispose();
  }
  fill.paint(c, Offset(-l.rect.width / 2, -l.rect.height / 2));
  fill.dispose();
}

/// The layer's rotated box as a path in oriented pixels.
Path rotatedBox(Layer l) {
  final a = l.rotation * math.pi / 180;
  final c = math.cos(a), s = math.sin(a);
  final ctr = l.rect.center, hw = l.rect.width / 2, hh = l.rect.height / 2;
  Offset p(double x, double y) => ctr + Offset(x * c - y * s, x * s + y * c);
  return Path()..addPolygon([p(-hw, -hh), p(hw, -hh), p(hw, hh), p(-hw, hh)], true);
}

/// Paints [doc] with origin at the crop's top-left, in oriented pixels.
/// With [cropped] false (crop tool) it paints the whole oriented frame and no layers.
void paintDoc(Canvas c, EditDoc doc, RenderSources src, {bool cropped = true, ui.Image? base}) {
  final size = src.srcSize;
  final o = doc.orientedSize(size);
  final crop = cropped ? doc.cropRect(size) : Offset.zero & o;
  final toOriented = doc.sourceToOriented(size).storage;
  final full = Rect.fromLTWH(0, 0, size.width, size.height);

  void inSource(void Function() draw) {
    c.save();
    c.transform(toOriented);
    draw();
    c.restore();
  }

  void image(ui.Image img, {FilterQuality q = FilterQuality.medium}) => inSource(
    () => c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      full,
      Paint()..filterQuality = q,
    ),
  );

  c.save();
  c.clipRect(Offset.zero & crop.size);
  c.translate(-crop.left, -crop.top);
  final cut = doc.cutout, matte = src.matte;
  if (cut != null && matte != null) {
    _paintCutoutBackground(c, cut.bg, crop, src, () => image(src.blurred(0.5)));
    c.saveLayer(crop, Paint());
    image(base ?? src.adjusted);
    // Keep only where matte + brush strokes are opaque.
    c.saveLayer(crop, Paint()..blendMode = BlendMode.dstIn);
    inSource(() {
      c.drawImageRect(
        matte,
        Rect.fromLTWH(0, 0, matte.width.toDouble(), matte.height.toDouble()),
        full,
        Paint()..filterQuality = FilterQuality.medium,
      );
      for (final s in cut.strokes) {
        _paintStroke(c, s);
      }
    });
    c.restore();
    c.restore();
  } else {
    image(base ?? src.adjusted);
  }
  // shortcut: blur/pixelate regions paint the whole photo inside their box, background included.
  final regions = [
    for (final l in doc.layers)
      if (l.kind == LayerKind.blur || l.kind == LayerKind.pixelate) l,
  ];
  final marks = [
    for (final l in doc.layers)
      if (l.kind != LayerKind.blur && l.kind != LayerKind.pixelate) l,
  ];
  if (cropped) {
    for (final l in regions) {
      c.save();
      c.clipPath(rotatedBox(l));
      l.kind == LayerKind.blur
          ? image(src.blurred(l.strength))
          : image(src.pixelated(l.strength), q: FilterQuality.none);
      c.restore();
    }
  }
  final v = doc.value(vignetteKey);
  if (v != 0) {
    final edge = (v > 0 ? const Color(0xFF000000) : const Color(0xFFFFFFFF)).withValues(alpha: v.abs() * 0.85);
    c.drawRect(
      crop,
      Paint()
        ..shader = RadialGradient(
          radius: 0.75,
          colors: [edge.withValues(alpha: 0), edge.withValues(alpha: 0), edge],
          stops: const [0, 0.45, 1],
        ).createShader(crop),
    );
  }
  // Text and drawings go on top of the photo's look (vignette included).
  if (cropped) {
    for (final l in marks) {
      c.save();
      c.translate(l.rect.center.dx, l.rect.center.dy);
      c.rotate(l.rotation * math.pi / 180);
      if (l.kind == LayerKind.text) {
        _paintText(c, l);
      } else if (l.kind == LayerKind.image) {
        c.scale(l.mirrorX ? -1 : 1, l.mirrorY ? -1 : 1);
        if (src.images[l.asset] case final img?) {
          c.drawImageRect(
            img,
            Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
            Rect.fromCenter(center: Offset.zero, width: l.rect.width, height: l.rect.height),
            Paint()
              ..filterQuality = FilterQuality.medium
              ..color = Color.fromRGBO(0, 0, 0, l.opacity),
          );
        }
      } else {
        c.scale(l.mirrorX ? -1 : 1, l.mirrorY ? -1 : 1);
        paintShape(c, l);
      }
      c.restore();
    }
  }
  c.restore();
}

void _paintCutoutBackground(Canvas c, int bg, Rect crop, RenderSources src, void Function() blurred) {
  if (bg == cutoutTransparent) return;
  if (bg == cutoutBlur) return blurred();
  if (bg != cutoutImage) return c.drawRect(crop, Paint()..color = Color(bg));
  final img = src.background;
  if (img == null) return;
  // Cover the crop, centred.
  final iw = img.width.toDouble(), ih = img.height.toDouble();
  final s = math.max(crop.width / iw, crop.height / ih);
  c.drawImageRect(
    img,
    Rect.fromLTWH(0, 0, iw, ih),
    Rect.fromCenter(center: crop.center, width: iw * s, height: ih * s),
    Paint()..filterQuality = FilterQuality.medium,
  );
}

/// Brush stroke on the matte layer: opaque restores the subject, clear erases it.
void _paintStroke(Canvas c, MaskStroke s) {
  final p = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..blendMode = s.keep ? BlendMode.srcOver : BlendMode.clear;
  if (s.points.length == 1) return c.drawCircle(s.points.first, s.radius, p);
  c.drawPath(
    Path()..addPolygon(s.points, false),
    p
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.radius * 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
}

/// Paints the whole output in frame pixels: letterbox background, then the cropped photo centred.
void paintFramed(Canvas c, EditDoc doc, RenderSources src) {
  if (doc.frameAspect == null) return paintDoc(c, doc, src);
  final f = doc.frameSize(src.srcSize), crop = doc.cropRect(src.srcSize).size, off = doc.contentOffset(src.srcSize);
  c.save();
  c.clipRect(Offset.zero & f);
  if (doc.frameColor != 0) {
    c.drawRect(Offset.zero & f, Paint()..color = Color(doc.frameColor));
  } else {
    // Blurred photo scaled to cover the frame, slightly darkened so the real photo stands out.
    final s = math.max(f.width / crop.width, f.height / crop.height);
    c.save();
    c.translate((f.width - crop.width * s) / 2, (f.height - crop.height * s) / 2);
    c.scale(s);
    paintDoc(c, doc.copyWith(layers: const [], cutout: null), src, base: src.blurred(1));
    c.drawRect(Offset.zero & crop, Paint()..color = const Color(0x26000000));
    c.restore();
  }
  c.translate(off.dx, off.dy);
  paintDoc(c, doc, src);
  c.restore();
}

/// Full-resolution render of [doc] as straight-alpha RGBA, ready for the Rust encoder.
/// [matte] and [background] are the cutout inputs (see [RenderSources.matte]).
Future<(Uint8List, int, int)> renderFull(
  ui.Image original,
  EditDoc doc, {
  ui.Image? matte,
  ui.Image? background,
  Map<String, ui.Image> images = const {},
}) async {
  final srcSize = Size(original.width.toDouble(), original.height.toDouble());
  final src = RenderSources.build(original, srcSize, doc.adjust)
    ..matte = matte
    ..background = background
    ..images = images;
  final frame = doc.frameSize(srcSize);
  final out = doc.outSize(srcSize);
  final w = math.max(1, out.width.round()), h = math.max(1, out.height.round());
  final img = _draw(w, h, (c) {
    c.scale(w / frame.width, h / frame.height);
    paintFramed(c, doc, src);
  });
  final data = await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  img.dispose();
  src.dispose();
  return (data!.buffer.asUint8List(), w, h);
}
