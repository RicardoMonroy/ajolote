import 'dart:ui';

import 'package:ajolote/model/batch.dart';
import 'package:ajolote/model/edit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  const a = Size(400, 200), b = Size(800, 400), tall = Size(200, 400);
  final text = Layer(id: 't', kind: LayerKind.text, rect: const Rect.fromLTWH(10, 10, 40, 20), text: 'Hola', strokeWidth: 2);
  final from = EditDoc(
    adjust: const {'exposure': 0.3},
    crop: const Rect.fromLTWH(100, 0, 200, 200),
    layers: [text],
    cutout: const Cutout(
      bg: 0xFFFFFFFF,
      strokes: [MaskStroke(keep: true, radius: 3, points: [Offset.zero])],
    ),
  );

  test('same aspect, double size: crop and layers scale, strokes dropped', () {
    final d = transferDoc(from, a, b, const BatchParts());
    expect(d.adjust, {'exposure': 0.3});
    expect(d.crop, const Rect.fromLTWH(200, 0, 400, 400));
    // Layer centre (30,20) is (-70,20) from the crop corner -> doubled.
    expect(d.layers.single.rect, Rect.fromCenter(center: const Offset(200 - 140, 40), width: 80, height: 40));
    expect(d.layers.single.strokeWidth, 4);
    expect(d.cutout!.bg, 0xFFFFFFFF);
    expect(d.cutout!.strokes, isEmpty);
  });

  test('parts can be left out', () {
    final d = transferDoc(from, a, b, const BatchParts(adjust: false, layers: false, cutout: false));
    expect(d.adjust, isEmpty);
    expect(d.layers, isEmpty);
    expect(d.cutout, isNull);
    expect(d.crop, isNotNull);
  });

  test('preset output size keeps its aspect on a differently shaped photo', () {
    final preset = from.copyWith(outputSize: const Size(1080, 1080), layers: const []);
    final d = transferDoc(preset, a, tall, const BatchParts());
    final c = d.crop!;
    expect(c.width, closeTo(c.height, 1e-9));
    expect(d.outputSize, const Size(1080, 1080));
  });

  test('maxSide only shrinks', () {
    expect(transferDoc(const EditDoc(), a, b, const BatchParts(), maxSide: 200).outputSize, const Size(200, 100));
    expect(transferDoc(const EditDoc(), a, b, const BatchParts(), maxSide: 2000).outputSize, isNull);
  });

  test('output names never overwrite', () {
    final taken = {p.join('o', 'foto_x.jpg'), p.join('o', 'foto_x (2).jpg')};
    expect(batchOutputPath('o', p.join('in', 'foto.png'), '_x', 'jpg', taken.contains), p.join('o', 'foto_x (3).jpg'));
    expect(batchOutputPath('o', p.join('in', 'otra.png'), '', 'webp', taken.contains), p.join('o', 'otra.webp'));
  });
}
