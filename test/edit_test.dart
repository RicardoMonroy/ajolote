import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ajolote/editor/overlays.dart';
import 'package:ajolote/model/edit.dart';
import 'package:ajolote/model/presets.dart';
import 'package:ajolote/model/project.dart';
import 'package:flutter/painting.dart' show MatrixUtils;
import 'package:flutter_test/flutter_test.dart';

void main() {
  const src = Size(400, 200);
  const layer = Layer(id: 'a', kind: LayerKind.blur, rect: Rect.fromLTWH(10, 20, 30, 40));
  final doc = const EditDoc(crop: Rect.fromLTWH(50, 10, 100, 80), layers: [layer]);

  test('four clockwise turns are identity; turns swap the oriented size', () {
    var d = doc;
    d = d.rotated(src, cw: true);
    expect(d.orientedSize(src), const Size(200, 400));
    // (x,y) -> (H - y, x): crop LTRB (50,10,150,90) -> (110,50,190,150)
    expect(d.crop, const Rect.fromLTRB(110, 50, 190, 150));
    for (var i = 0; i < 3; i++) {
      d = d.rotated(src, cw: true);
    }
    expect(d.quarterTurns, 0);
    expect(d.crop, doc.crop);
    expect(d.layers.single.rect, layer.rect);
  });

  test('cw then ccw is identity, including flips', () {
    final f = doc.flipped(src, horizontal: true);
    final back = f.rotated(src, cw: true).rotated(src, cw: false);
    expect([back.quarterTurns, back.flipH, back.flipV, back.crop], [0, true, false, f.crop]);
  });

  test('rotating swaps flip axes; flipping twice is identity and mirrors the angle', () {
    final f = doc.copyWith(angle: 5).flipped(src, horizontal: true);
    expect([f.flipH, f.angle, f.crop], [true, -5.0, const Rect.fromLTRB(250, 10, 350, 90)]);
    final r = f.rotated(src, cw: true);
    expect([r.flipH, r.flipV], [false, true]);
    final ff = f.flipped(src, horizontal: true);
    expect([ff.flipH, ff.angle, ff.crop], [false, 5.0, doc.crop]);
  });

  test('fillScale is 1 without straighten and grows with the angle', () {
    expect(const EditDoc().fillScale(src), 1);
    final s = const EditDoc(angle: 10).fillScale(src);
    expect(s, greaterThan(1));
    expect(const EditDoc(angle: -10).fillScale(src), s);
  });

  test('outSize defaults to crop and withValue drops zeros', () {
    expect(doc.outSize(src), const Size(100, 80));
    expect(doc.copyWith(outputSize: const Size(50, 40)).outSize(src), const Size(50, 40));
    expect(const EditDoc().outSize(src), src);
    final d = const EditDoc().withValue('contrast', 0.3);
    expect(d.adjust, {'contrast': 0.3});
    expect(d.withValue('contrast', 0).adjust, isEmpty);
  });

  test('json and .ajolote project roundtrip', () {
    final d = doc.copyWith(
      quarterTurns: 1,
      flipV: true,
      angle: 3.5,
      outputSize: const Size(640, 480),
      frameAspect: 16 / 9,
      frameColor: 0xFF123456,
      adjust: {'exposure': 0.2},
      layers: [
        layer,
        const Layer(
          id: 't',
          kind: LayerKind.text,
          rect: Rect.fromLTWH(1, 2, 3, 4),
          text: 'Hola\nmundo',
          color: 0xFF000000,
          outline: false,
        ),
      ],
    );
    final original = Uint8List.fromList([1, 2, 3, 4]);
    final (bytes, name, back, noMatte, noBg, noImages) = decodeProject(encodeProject(original, 'foto.JPG', d));
    expect(bytes, original);
    expect(name, 'original.jpg');
    expect(back.toJson(), d.toJson());
    expect((noMatte, noBg), (null, null));
    expect(noImages, isEmpty);

    // Cutout: strokes in the doc, matte and background image stored beside it.
    final cut = d.copyWith(
      cutout: const Cutout(
        bg: cutoutBlur,
        strokes: [MaskStroke(keep: false, radius: 4.5, points: [Offset(1, 2), Offset(3, 4)])],
      ),
    );
    final matte = Matte(2, 1, Uint8List.fromList([0, 255]));
    final (_, _, back2, m, bg, _) = decodeProject(
      encodeProject(original, 'foto.jpg', cut, matte: matte, background: Uint8List.fromList([9])),
    );
    expect(back2.toJson(), cut.toJson());
    expect(jsonEncode(back2.toJson()), contains('"keep":false'));
    expect((m!.width, m.height), (2, 1));
    expect(m.alpha, [0, 255]);
    expect(bg, [9]);
    expect(() => Matte.fromBytes(Uint8List(9)), throwsFormatException);

    // Image layers: only pictures still referenced are stored.
    final withImage = d.copyWith(
      layers: [const Layer(id: 'i', kind: LayerKind.image, rect: Rect.fromLTWH(0, 0, 10, 10), asset: 'logo')],
    );
    final (_, _, back3, _, _, imgs) = decodeProject(
      encodeProject(
        original,
        'foto.jpg',
        withImage,
        images: {'logo': Uint8List.fromList([7]), 'borrada': Uint8List.fromList([8])},
      ),
    );
    expect(back3.layers.single.asset, 'logo');
    expect(imgs.keys, ['logo']);
    expect(imgs['logo'], [7]);
    expect(() => decodeProject(Uint8List.fromList([1, 2, 3])), throwsA(anything));
  });

  test('sourceToOriented follows turns and flips (brush strokes land on the right pixel)', () {
    Offset map(EditDoc d, Offset p) => MatrixUtils.transformPoint(d.sourceToOriented(src), p);
    expect(map(const EditDoc(), const Offset(10, 20)), const Offset(10, 20));
    // One clockwise turn: source top-left goes to the oriented top-right (oriented is 200x400).
    final cw = const EditDoc().rotated(src, cw: true);
    final tl = map(cw, Offset.zero);
    expect(tl.dx, closeTo(200, 1e-9));
    expect(tl.dy, closeTo(0, 1e-9));
    final fl = map(const EditDoc().flipped(src, horizontal: true), const Offset(10, 20));
    expect(fl.dx, closeTo(390, 1e-9));
    expect(fl.dy, closeTo(20, 1e-9));
  });

  test('history: preview, commit, undo, redo', () {
    final h = History();
    const a = EditDoc(angle: 1), b = EditDoc(angle: 2);
    h.preview(a);
    expect(h.doc, a);
    expect(h.canUndo, isTrue);
    h.undo(); // drops the uncommitted preview
    expect(h.doc.angle, 0);
    h.commit(a);
    h.preview(b);
    h.commit();
    expect(h.doc, b);
    h.undo();
    expect(h.doc, a);
    h.redo();
    expect(h.doc, b);
    h.undo();
    h.commit(const EditDoc(angle: 9)); // new branch drops redo
    expect(h.canRedo, isFalse);
  });

  test('centeredAspect and resizeCrop keep aspect and stay in the frame', () {
    const frame = Size(400, 200);
    expect(centeredAspect(frame, 1), const Rect.fromLTWH(100, 0, 200, 200));
    expect(centeredAspect(frame, 4), const Rect.fromLTWH(0, 50, 400, 100));

    const start = Rect.fromLTWH(100, 50, 100, 100);
    final r = resizeCrop(start, CropHandle.br, const Offset(500, 20), frame, 1, 16);
    expect(r.width / r.height, closeTo(1, 1e-9));
    expect(r.topLeft, start.topLeft); // opposite corner anchored
    expect(r.bottom, lessThanOrEqualTo(200));

    final moved = resizeCrop(start, CropHandle.move, const Offset(-500, 500), frame, null, 16);
    expect(moved, const Rect.fromLTWH(0, 100, 100, 100));

    final tiny = resizeCrop(start, CropHandle.l, const Offset(500, 0), frame, null, 16);
    expect(tiny.width, 16);
  });

  test('layers turn with the photo: centre mapped, size kept, rotation +90', () {
    const l = Layer(id: 'r', kind: LayerKind.rect, rect: Rect.fromLTWH(10, 20, 30, 40), rotation: 10);
    final d = const EditDoc(layers: [l]).rotated(src, cw: true);
    final r = d.layers.single;
    // centre (25,40) -> (H - y, x) = (160, 25)
    expect(r.rect, Rect.fromCenter(center: const Offset(160, 25), width: 30, height: 40));
    expect(r.rotation, 100);
    final back = d.rotated(src, cw: false).layers.single;
    expect(back.rect, l.rect);
    expect(back.rotation, closeTo(10, 1e-9));
  });

  test('flipping mirrors layers locally and negates rotation (text never mirrors visually)', () {
    const l = Layer(id: 'a', kind: LayerKind.line, rect: Rect.fromLTWH(0, 0, 100, 4), rotation: 30, headEnd: true);
    final f = const EditDoc(layers: [l]).flipped(src, horizontal: true).layers.single;
    expect([f.rotation, f.mirrorX, f.mirrorY], [-30, true, false]);
    expect(f.rect.center, const Offset(350, 2));
    final v = const EditDoc(layers: [l]).flipped(src, horizontal: false).layers.single;
    expect([v.rotation, v.mirrorX, v.mirrorY], [-30, false, true]);
  });

  test('line ends roundtrip and bounds of a rotated box', () {
    const base = Layer(id: 'l', kind: LayerKind.line, rect: Rect.zero);
    final l = base.withEnds(const Offset(10, 10), const Offset(110, 110), 4);
    expect(l.rotation, closeTo(45, 1e-9));
    final (a, b) = l.ends;
    expect((a - const Offset(10, 10)).distance, lessThan(1e-9));
    expect((b - const Offset(110, 110)).distance, lessThan(1e-9));
    const sq = Layer(id: 's', kind: LayerKind.rect, rect: Rect.fromLTWH(0, 0, 100, 100), rotation: 45);
    expect(sq.bounds.width, closeTo(100 * 1.4142135, 1e-4));
  });

  test('anchoredResize keeps the rotated top-left corner fixed', () {
    const l = Layer(id: 'r', kind: LayerKind.rect, rect: Rect.fromLTWH(0, 0, 100, 50), rotation: 90);
    Offset tl(Layer x) {
      final s = x.rect.width / 2, t = x.rect.height / 2; // rotated 90: (-w/2,-h/2) -> (h/2, -w/2)
      return x.rect.center + Offset(t, -s);
    }

    final r = l.copyWith(rect: anchoredResize(l, 200, 80));
    expect((tl(r) - tl(l)).distance, lessThan(1e-9));
    expect(r.rect.size, const Size(200, 80));
  });

  test('snapAngle and normalizeDegrees', () {
    expect(snapAngle(43), 45);
    expect(snapAngle(30), 30);
    expect(snapAngle(-182), 180);
    expect(normalizeDegrees(270), -90);
    expect(normalizeDegrees(-180), 180);
  });

  test('shape layer json keeps every field; old projects get defaults', () {
    const l = Layer(
      id: 'p',
      kind: LayerKind.pen,
      rect: Rect.fromLTWH(1, 2, 3, 4),
      rotation: 12,
      mirrorX: true,
      color: 0xFF112233,
      strokeWidth: 7,
      fill: 0xFF445566,
      opacity: 0.5,
      dashed: true,
      headStart: true,
      sides: 7,
      number: 3,
      points: [Offset(0, 0), Offset(0.5, 1)],
    );
    expect(Layer.fromJson(l.toJson()).toJson(), l.toJson());
    final old = Layer.fromJson({
      'id': 'x',
      'kind': 'blur',
      'rect': [0, 0, 1, 1],
      'strength': 0.3,
      'text': '',
      'color': 1,
      'outline': true,
    });
    expect([old.rotation, old.opacity, old.points], [0, 1, isEmpty]);
  });

  test('letterbox frame: size, centred content, output defaults to the frame', () {
    // crop 100x80 into 1:1 -> 100x100, content 10 px from the top
    final d = doc.copyWith(frameAspect: 1);
    expect(d.frameSize(src), const Size(100, 100));
    expect(d.contentOffset(src), const Offset(0, 10));
    expect(d.outSize(src), const Size(100, 100));
    // into 16:9 -> wider
    final w = doc.copyWith(frameAspect: 16 / 9);
    expect(w.frameSize(src).height, 80);
    expect(w.frameSize(src).width, closeTo(142.22, 0.01));
    // a letterbox keeps its preset size when the photo turns
    final r = doc.copyWith(frameAspect: 1, outputSize: const Size(1080, 1080)).rotated(src, cw: true);
    expect(r.outputSize, const Size(1080, 1080));
  });

  test('custom size presets persist', () async {
    final dir = Directory.systemTemp.createTempSync('ajolote_presets');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = CustomPresets(dir.path);
    expect(await store.load(), isEmpty);
    const list = [SizePreset('Blog', 1600, 900), SizePreset('Avatar', 400, 400)];
    await store.save(list);
    expect(await CustomPresets(dir.path).load(), list);
    File('${dir.path}/size_presets.json').writeAsStringSync('{roto');
    expect(await store.load(), isEmpty);
  });
}
