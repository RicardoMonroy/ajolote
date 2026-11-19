import 'dart:math' as math;
import 'dart:ui';

import 'package:path/path.dart' as p;

import 'edit.dart';

/// Which parts of an edit are copied to the other photos of a batch.
class BatchParts {
  const BatchParts({this.adjust = true, this.geometry = true, this.layers = true, this.cutout = true});
  final bool adjust; // colour sliders, filters, vignette
  final bool geometry; // turns, flips, straighten, crop, frame, output size
  final bool layers; // text, drawings, blur zones
  final bool cutout; // background removal (the model runs on each photo)
}

/// [from] (made on a photo of size [fromSrc]) adapted to a photo of size [toSrc]:
/// crop and layers keep their relative place, a fixed output size keeps its aspect,
/// brush strokes on the cutout are dropped (they belong to the other photo).
EditDoc transferDoc(EditDoc from, Size fromSrc, Size toSrc, BatchParts parts, {int? maxSide}) {
  var d = const EditDoc();
  if (parts.adjust) d = d.copyWith(adjust: Map.of(from.adjust));
  if (parts.geometry) {
    d = d.copyWith(
      quarterTurns: from.quarterTurns,
      flipH: from.flipH,
      flipV: from.flipV,
      angle: from.angle,
      frameAspect: from.frameAspect,
      frameColor: from.frameColor,
      outputSize: from.outputSize,
    );
    final c = from.crop;
    if (c != null) {
      final fo = from.orientedSize(fromSrc), to = d.orientedSize(toSrc);
      var r = Rect.fromLTRB(
        c.left / fo.width * to.width,
        c.top / fo.height * to.height,
        c.right / fo.width * to.width,
        c.bottom / fo.height * to.height,
      );
      // A fixed output size (social preset) needs the crop's aspect, or the result would stretch.
      final out = from.outputSize;
      if (out != null && from.frameAspect == null) r = _fitAspect(r, out.width / out.height);
      d = d.copyWith(crop: r);
    }
  }
  if (parts.layers && from.layers.isNotEmpty) {
    final a = from.cropRect(fromSrc), b = d.cropRect(toSrc);
    final k = b.shortestSide / a.shortestSide;
    d = d.copyWith(
      layers: [
        for (final l in from.layers)
          l.copyWith(
            rect: Rect.fromCenter(
              center:
                  b.topLeft +
                  Offset(
                    (l.rect.center.dx - a.left) / a.width * b.width,
                    (l.rect.center.dy - a.top) / a.height * b.height,
                  ),
              width: l.rect.width * k,
              height: l.rect.height * k,
            ),
            strokeWidth: l.strokeWidth * k,
          ),
      ],
    );
  }
  if (parts.cutout && from.cutout != null) d = d.copyWith(cutout: Cutout(bg: from.cutout!.bg));
  return maxSide == null ? d : limitSide(d, toSrc, maxSide);
}

/// [d] with its output shrunk so the long side is at most [maxSide] (never enlarged).
EditDoc limitSide(EditDoc d, Size src, int maxSide) {
  final out = d.outSize(src);
  final s = maxSide / math.max(out.width, out.height);
  return s >= 1 ? d : d.copyWith(outputSize: Size((out.width * s).roundToDouble(), (out.height * s).roundToDouble()));
}

/// Largest rect with [aspect] centred in [r].
Rect _fitAspect(Rect r, double aspect) {
  var w = r.width, h = w / aspect;
  if (h > r.height) {
    h = r.height;
    w = h * aspect;
  }
  return Rect.fromCenter(center: r.center, width: w, height: h);
}

/// Output path for [source] in [dir]: same name + [suffix] + `.ext`, never overwriting
/// ([exists] is asked; " (2)", " (3)"... are added).
String batchOutputPath(String dir, String source, String suffix, String ext, bool Function(String) exists) {
  final base = '${p.basenameWithoutExtension(source)}$suffix';
  var path = p.join(dir, '$base.$ext');
  for (var n = 2; exists(path); n++) {
    path = p.join(dir, '$base ($n).$ext');
  }
  return path;
}
