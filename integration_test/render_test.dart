import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ajolote/editor/render.dart';
import 'package:ajolote/editor/segmenter.dart';
import 'package:ajolote/model/edit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// 40x20 source: left half red, right half blue, 2x2 green marker at the top-left corner.
const w = 40, h = 20;
Uint8List source() {
  final px = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      final marker = x < 2 && y < 2;
      px.setAll(i, marker ? [0, 255, 0, 255] : (x < w / 2 ? [255, 0, 0, 255] : [0, 0, 255, 255]));
    }
  }
  return px;
}

Future<ui.Image> toImage(Uint8List px) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

List<int> at(Uint8List px, int width, int x, int y) => px.sublist((y * width + x) * 4, (y * width + x) * 4 + 4);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late ui.Image img;
  setUpAll(() async {
    await loadShaders();
    img = await toImage(source());
  });

  Future<(Uint8List, int, int)> render(EditDoc d) => renderFull(img, d);

  test('neutral edit reproduces the source (shader is not flipped)', () async {
    final (px, rw, rh) = await render(const EditDoc());
    expect([rw, rh], [w, h]);
    final src = source();
    for (var i = 0; i < px.length; i++) {
      expect((px[i] - src[i]).abs(), lessThanOrEqualTo(2), reason: 'byte $i');
    }
  });

  test('rotate clockwise: size swaps and the top-left marker goes top-right', () async {
    final (px, rw, rh) = await render(const EditDoc().rotated(const ui.Size(40, 20), cw: true));
    expect([rw, rh], [h, w]);
    expect(at(px, rw, rw - 1, 0), [0, 255, 0, 255]);
    expect(at(px, rw, 0, rh - 1), [0, 0, 255, 255]); // old bottom-right blue -> bottom-left
  });

  test('flip horizontal moves the marker to the top-right', () async {
    final (px, rw, _) = await render(const EditDoc().flipped(const ui.Size(40, 20), horizontal: true));
    expect(at(px, rw, rw - 1, 0), [0, 255, 0, 255]);
    expect(at(px, rw, 0, 10), [0, 0, 255, 255]);
  });

  test('crop and resize', () async {
    final (px, rw, rh) = await render(const EditDoc(crop: ui.Rect.fromLTWH(20, 0, 20, 20)));
    expect([rw, rh], [20, 20]);
    expect(at(px, rw, 10, 10), [0, 0, 255, 255]);
    final (_, ow, oh) = await render(const EditDoc(outputSize: ui.Size(20, 10)));
    expect([ow, oh], [20, 10]);
  });

  test('saturation -1 gives grey; brightness lifts dark channels', () async {
    final (px, rw, _) = await render(const EditDoc(adjust: {'saturation': -1}));
    final p = at(px, rw, 5, 10);
    expect((p[0] - p[1]).abs() + (p[1] - p[2]).abs(), lessThan(4));
    final (bright, bw, _) = await render(const EditDoc(adjust: {'brightness': 0.5}));
    expect(at(bright, bw, 30, 10)[1], greaterThan(20));
    expect(at(bright, bw, 30, 10)[3], 255);
  });

  test('blur and pixelate only touch their region; text draws pixels', () async {
    const region = ui.Rect.fromLTWH(10, 0, 20, 20);
    final (blur, bw, _) = await render(
      const EditDoc(
        layers: [Layer(id: 'b', kind: LayerKind.blur, rect: region, strength: 1)],
      ),
    );
    final mid = at(blur, bw, 19, 10);
    expect(mid[0], inInclusiveRange(20, 235), reason: 'red/blue edge is mixed');
    expect(mid[2], inInclusiveRange(20, 235));
    expect(at(blur, bw, 2, 10), [255, 0, 0, 255], reason: 'outside region untouched');

    final (pix, pw, _) = await render(
      const EditDoc(
        layers: [Layer(id: 'p', kind: LayerKind.pixelate, rect: region, strength: 1)],
      ),
    );
    expect(at(pix, pw, 2, 10), [255, 0, 0, 255]);

    final (txt, tw, _) = await render(
      const EditDoc(
        layers: [
          Layer(
            id: 't',
            kind: LayerKind.text,
            rect: ui.Rect.fromLTWH(22, 2, 16, 16),
            text: 'A',
            color: 0xFFFFFF00,
            outline: false,
          ),
        ],
      ),
    );
    final changed = [
      for (var y = 2; y < 18; y++)
        for (var x = 22; x < 38; x++) at(txt, tw, x, y),
    ].where((p) => p[0] > 100 && p[1] > 100);
    expect(changed, isNotEmpty, reason: 'yellow text pixels');
  });

  test('cutout: matte keeps the left half; strokes erase/restore; backgrounds; follows rotation', () async {
    // Matte at half resolution (any scale works): left half subject, right half background.
    final alpha = Uint8List(20 * 10);
    for (var y = 0; y < 10; y++) {
      for (var x = 0; x < 10; x++) {
        alpha[y * 20 + x] = 255;
      }
    }
    final matte = await matteImage(Matte(20, 10, alpha));
    Future<Uint8List> cut(EditDoc d) async => (await renderFull(img, d, matte: matte)).$1;

    final tr = await cut(const EditDoc(cutout: Cutout()));
    expect(at(tr, w, 5, 10), [255, 0, 0, 255]);
    expect(at(tr, w, 35, 10)[3], 0, reason: 'background is transparent');

    final white = await cut(const EditDoc(cutout: Cutout(bg: 0xFFFFFFFF)));
    expect(at(white, w, 35, 10), [255, 255, 255, 255]);

    // Erase a dot inside the subject, restore one in the background (source pixels).
    final brushed = await cut(
      const EditDoc(
        cutout: Cutout(
          strokes: [
            MaskStroke(keep: false, radius: 3, points: [ui.Offset(5, 10)]),
            MaskStroke(keep: true, radius: 3, points: [ui.Offset(35, 10)]),
          ],
        ),
      ),
    );
    expect(at(brushed, w, 5, 10)[3], 0);
    expect(at(brushed, w, 35, 10), [0, 0, 255, 255]);

    // Rotated doc: matte turns with the photo (subject = left half -> top half).
    final rot = const EditDoc(cutout: Cutout()).rotated(const ui.Size(40, 20), cw: true);
    final (rp, rw, _) = await renderFull(img, rot, matte: matte);
    expect(at(rp, rw, 10, 5), [255, 0, 0, 255]);
    expect(at(rp, rw, 10, 35)[3], 0);

    // Blurred background renders something opaque where the background was.
    final blur = await cut(const EditDoc(cutout: Cutout(bg: cutoutBlur)));
    expect(at(blur, w, 35, 10)[3], 255);
    matte.dispose();
  });

  test('image layer: picture drawn in its box with opacity; missing picture draws nothing', () async {
    // 2x1 picture: white | black, stretched over a 20x10 box at (10,5).
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      Uint8List.fromList([255, 255, 255, 255, 0, 0, 0, 255]),
      2,
      1,
      ui.PixelFormat.rgba8888,
      c.complete,
    );
    final pic = await c.future;
    const box = ui.Rect.fromLTWH(10, 5, 20, 10);
    Future<Uint8List> draw(Layer l) async => (await renderFull(img, EditDoc(layers: [l]), images: {'p': pic})).$1;
    final full = await draw(const Layer(id: 'i', kind: LayerKind.image, rect: box, asset: 'p'));
    expect(at(full, w, 12, 10), [255, 255, 255, 255]);
    expect(at(full, w, 28, 10), [0, 0, 0, 255]);
    expect(at(full, w, 5, 10), [255, 0, 0, 255], reason: 'outside the box: photo');
    final half = await draw(const Layer(id: 'i', kind: LayerKind.image, rect: box, asset: 'p', opacity: 0.5));
    expect(at(half, w, 28, 10)[2], inInclusiveRange(120, 135), reason: 'black at 50 % over blue');
    final mirrored = await draw(const Layer(id: 'i', kind: LayerKind.image, rect: box, asset: 'p', mirrorX: true));
    expect(at(mirrored, w, 12, 10), [0, 0, 0, 255]);
    final missing = await draw(const Layer(id: 'i', kind: LayerKind.image, rect: box, asset: 'nada'));
    expect(at(missing, w, 12, 10), [255, 0, 0, 255]);
    pic.dispose();
  });

  test('letterbox: solid colour bands around the photo; blurred band renders', () async {
    final (px, rw, rh) = await render(const EditDoc(frameAspect: 1, frameColor: 0xFF00FF00));
    expect([rw, rh], [40, 40]);
    expect(at(px, rw, 30, 2), [0, 255, 0, 255], reason: 'top band');
    expect(at(px, rw, 30, 37), [0, 255, 0, 255], reason: 'bottom band');
    expect(at(px, rw, 30, 20), [0, 0, 255, 255], reason: 'photo in the middle');
    final (blur, bw, bh) = await render(const EditDoc(frameAspect: 1, outputSize: ui.Size(80, 80)));
    expect([bw, bh], [80, 80]);
    expect(at(blur, bw, 60, 4)[3], 255);
  });

  group('shapes on a 200x100 black image', () {
    late ui.Image black;
    setUpAll(() async {
      final px = Uint8List(200 * 100 * 4);
      for (var i = 3; i < px.length; i += 4) {
        px[i] = 255;
      }
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(px, 200, 100, ui.PixelFormat.rgba8888, c.complete);
      black = await c.future;
    });

    Future<Uint8List> draw(Layer l) async => (await renderFull(black, EditDoc(layers: [l]))).$1;
    List<int> rgb(Uint8List px, int x, int y) => at(px, 200, x, y).sublist(0, 3);
    const white = [255, 255, 255];
    const base = Layer(id: 'a', kind: LayerKind.line, rect: ui.Rect.zero, strokeWidth: 4);

    test('arrow: shaft, head at the end, nothing elsewhere', () async {
      final px = await draw(
        base.copyWith(headEnd: true).withEnds(const ui.Offset(20, 50), const ui.Offset(180, 50), 4),
      );
      expect(rgb(px, 100, 50), white);
      expect(rgb(px, 165, 57), white, reason: 'head is wider than the shaft');
      expect(rgb(px, 30, 57), [0, 0, 0], reason: 'no head at the start');
      expect(rgb(px, 100, 40), [0, 0, 0]);
    });

    test('mirrorX puts the head at the other end', () async {
      final l = base.copyWith(headEnd: true).withEnds(const ui.Offset(20, 50), const ui.Offset(180, 50), 4);
      final px = await draw(l.copyWith(mirrorX: true));
      expect(rgb(px, 35, 57), white);
      expect(rgb(px, 170, 57), [0, 0, 0]);
    });

    test('rotated filled rect and opacity', () async {
      const r = Layer(
        id: 'r',
        kind: LayerKind.rect,
        rect: ui.Rect.fromLTWH(50, 40, 100, 20),
        rotation: 90,
        fill: 0xFFFF0000,
        strokeWidth: 0,
      );
      final px = await draw(r);
      expect(rgb(px, 100, 90), [255, 0, 0], reason: 'turned upright: spans y 0..100');
      expect(rgb(px, 140, 50), [0, 0, 0]);
      final half = await draw(r.copyWith(fill: 0xFFFFFFFF, opacity: 0.5));
      expect(rgb(half, 100, 50)[0], inInclusiveRange(118, 138));
    });

    test('step circle and pen stroke draw pixels', () async {
      final step = await draw(
        const Layer(
          id: 's',
          kind: LayerKind.step,
          rect: ui.Rect.fromLTWH(80, 30, 40, 40),
          color: 0xFFE63946,
          number: 3,
        ),
      );
      expect(rgb(step, 85, 50)[0], greaterThan(150), reason: 'red disc');
      final pen = await draw(
        const Layer(
          id: 'p',
          kind: LayerKind.pen,
          rect: ui.Rect.fromLTWH(10, 10, 180, 80),
          strokeWidth: 6,
          points: [ui.Offset(0, 0), ui.Offset(0.5, 0.5), ui.Offset(1, 1)],
        ),
      );
      expect(rgb(pen, 100, 50), white);
      expect(rgb(pen, 100, 15), [0, 0, 0]);
    });
  });
}
