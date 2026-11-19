import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show IconData, Icons;
import 'package:flutter/painting.dart';

import '../model/edit.dart';
import '../model/presets.dart';
import 'overlays.dart';
import 'render.dart';
import 'segmenter.dart';
import '../src/rust/api/imaging.dart' as rs;

enum EditTool { adjust, filters, crop, retouch, text, draw, image, background, size }

/// Entries of the drawing palette. [make] turns the style template into the new layer's template.
class DrawPreset {
  const DrawPreset(this.label, this.icon, this.kind, [this.make]);
  final String label;
  final IconData icon;
  final LayerKind kind;
  final Layer Function(Layer style)? make;
}

const drawPresets = [
  DrawPreset('Flecha', Icons.arrow_forward, LayerKind.line, _arrow),
  DrawPreset('Línea', Icons.horizontal_rule, LayerKind.line),
  DrawPreset('Rectángulo', Icons.crop_square, LayerKind.rect),
  DrawPreset('Elipse', Icons.circle_outlined, LayerKind.ellipse),
  DrawPreset('Polígono', Icons.hexagon_outlined, LayerKind.polygon, _hexagon),
  DrawPreset('Estrella', Icons.star_border, LayerKind.star),
  DrawPreset('Lápiz', Icons.gesture, LayerKind.pen),
  DrawPreset('Resaltador', Icons.highlight, LayerKind.pen, _highlighter),
  DrawPreset('Paso numerado', Icons.looks_one_outlined, LayerKind.step),
];

Layer _arrow(Layer s) => s.copyWith(headEnd: true);
Layer _hexagon(Layer s) => s.copyWith(sides: 6);
Layer _highlighter(Layer s) => s.copyWith(strokeWidth: s.strokeWidth * 5, opacity: 0.4, color: 0xFFFFD60A);

/// Tools whose layers can be selected and moved on the photo.
const layerTools = {EditTool.retouch, EditTool.text, EditTool.draw, EditTool.image};

/// Editing state for the photo on screen: history, preview sources, tool and selection.
class EditorController extends ChangeNotifier {
  EditorController(this.original, this.history)
    : srcSize = Size(original.width.toDouble(), original.height.toDouble()),
      _proxy = downscale(original, previewMaxSide) {
    _sources = RenderSources.build(_proxy, srcSize, doc.adjust);
    unawaited(_loadAssetImages());
  }

  final ui.Image original;
  final History history;
  final Size srcSize;
  final ui.Image _proxy;
  late RenderSources _sources;

  EditTool? tool;
  String? selectedId;
  double? cropAspect; // null = free

  /// Armed drawing preset (index in [drawPresets]); null = select/move.
  int? drawPreset;

  /// Style for the next drawing; edits to a selected drawing also update it.
  late Layer drawStyle = Layer(
    id: '',
    kind: LayerKind.rect,
    rect: Rect.zero,
    color: 0xFFE63946,
    strokeWidth: math.max(2, (math.max(srcSize.width, srcSize.height) * 0.004).roundToDouble()),
  );

  // ---------- background removal state ----------

  ui.Image? _matte, _background;
  final _images = <String, ui.Image>{};
  Map<String, ui.Image> get images => _images;
  bool segmenting = false;
  ui.Image? get matte => _matte;
  ui.Image? get background => _background;
  bool _disposed = false;

  /// Refine brush: restore the subject (true) or erase (false); size as a fraction of the long side.
  bool brushKeep = false;
  double brushSize = 0.03;
  double get brushRadius => brushSize * math.max(srcSize.width, srcSize.height);

  /// The matte is ready and the background tool is open: drags paint the matte.
  bool get brushing => tool == EditTool.background && doc.cutout != null && _matte != null;

  double get maxStroke => math.max(8, (math.max(srcSize.width, srcSize.height) * 0.03).roundToDouble());

  RenderSources get sources => _sources;
  EditDoc get doc => history.doc;
  bool get cropping => tool == EditTool.crop;

  /// Size of the viewer's canvas: whole oriented image while cropping, else the (letterboxed) crop.
  Size get canvasSize => cropping ? doc.orientedSize(srcSize) : doc.frameSize(srcSize);

  /// The tool has changes on this photo (shown as a dot on its button).
  bool edited(EditTool t) {
    final d = doc;
    bool has(bool Function(Layer) f) => d.layers.any(f);
    return switch (t) {
      EditTool.adjust || EditTool.filters => d.adjust.isNotEmpty,
      EditTool.crop => d.crop != null || d.angle != 0 || d.quarterTurns != 0 || d.flipH || d.flipV,
      EditTool.retouch => has((l) => l.kind == LayerKind.blur || l.kind == LayerKind.pixelate),
      EditTool.text => has((l) => l.kind == LayerKind.text),
      EditTool.draw => has((l) => l.isShape),
      EditTool.image => has((l) => l.kind == LayerKind.image),
      EditTool.background => d.cutout != null,
      EditTool.size => d.outputSize != null || d.frameAspect != null,
    };
  }

  Layer? get selected => doc.layers.where((l) => l.id == selectedId).firstOrNull;

  void _changed(EditDoc before) {
    if (!mapEquals(before.adjust, doc.adjust)) {
      _sources.dispose();
      _sources = RenderSources.build(_proxy, srcSize, doc.adjust)
        ..matte = _matte
        ..background = _background
        ..images = _images;
    }
    if (selectedId != null && selected == null) selectedId = null;
    notifyListeners();
  }

  /// Apply [d]; with [commit] false it is a live preview (slider/drag) until [commit] is called.
  void set(EditDoc d, {bool commit = true}) {
    final before = doc;
    commit ? history.commit(d) : history.preview(d);
    _changed(before);
  }

  void commit() {
    history.commit();
    notifyListeners();
  }

  void undo() {
    final before = doc;
    history.undo();
    _changed(before);
  }

  void redo() {
    final before = doc;
    history.redo();
    _changed(before);
  }

  void reset() => set(const EditDoc());

  void setTool(EditTool? t) {
    tool = t;
    if (!layerTools.contains(t)) selectedId = null;
    if (t != EditTool.draw) drawPreset = null;
    notifyListeners();
  }

  void select(String? id) {
    selectedId = id;
    final l = selected;
    if (l != null) {
      tool = switch (l.kind) {
        LayerKind.text => EditTool.text,
        LayerKind.image => EditTool.image,
        LayerKind.blur || LayerKind.pixelate => EditTool.retouch,
        _ => EditTool.draw,
      };
      drawPreset = null;
    }
    notifyListeners();
  }

  // ---------- geometry ----------

  void rotate({required bool cw}) => set(doc.rotated(srcSize, cw: cw));

  void flip({required bool horizontal}) => set(doc.flipped(srcSize, horizontal: horizontal));

  void setCropAspect(double? aspect) {
    cropAspect = aspect;
    if (aspect != null) set(doc.copyWith(crop: centeredAspect(doc.orientedSize(srcSize), aspect), outputSize: null));
    notifyListeners();
  }

  /// Fit the photo to [p]: crop to its shape, or ([fill]) keep the whole crop and letterbox it
  /// with [frameColor] (0 = blurred photo).
  void applyPreset(SizePreset p, {required bool fill, int frameColor = 0}) {
    final out = Size(p.width.toDouble(), p.height.toDouble());
    if (fill) {
      set(doc.copyWith(frameAspect: p.aspect, frameColor: frameColor, outputSize: out));
    } else {
      cropAspect = p.aspect;
      set(doc.copyWith(crop: centeredAspect(doc.orientedSize(srcSize), p.aspect), frameAspect: null, outputSize: out));
    }
  }

  void clearPreset() => set(doc.copyWith(frameAspect: null, outputSize: null));

  void resetCrop() {
    cropAspect = null;
    set(doc.copyWith(crop: null, angle: 0, outputSize: null));
  }

  /// Crop rect changed by dragging; a resize set earlier would no longer match, so drop it.
  void setCrop(Rect r, {bool commit = false}) => set(
    doc.copyWith(crop: r, outputSize: doc.frameAspect == null ? null : doc.outputSize),
    commit: commit,
  );

  // ---------- layers ----------

  void addLayer(LayerKind kind) {
    final area = doc.cropRect(srcSize);
    final side = math.min(area.width, area.height);
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    var l = Layer(
      id: id,
      kind: kind,
      rect: Rect.fromCenter(
        center: area.center,
        width: side * 0.4,
        height: side * (kind == LayerKind.text ? 0.1 : 0.3),
      ),
      text: kind == LayerKind.text ? 'Texto' : '',
    );
    if (kind == LayerKind.text) {
      final r = fitTextRect(l);
      l = l.copyWith(rect: r.shift(Offset(-r.width / 2 + side * 0.2, 0)));
    }
    selectedId = id;
    set(doc.copyWith(layers: [...doc.layers, l]));
  }

  void updateLayer(Layer l, {bool commit = true}) {
    var next = l;
    if (l.kind == LayerKind.text) next = l.copyWith(rect: fitTextRect(l));
    set(doc.copyWith(layers: [for (final x in doc.layers) x.id == l.id ? next : x]), commit: commit);
  }

  // ---------- drawing ----------

  void armDraw(int? preset) {
    drawPreset = preset;
    if (preset != null) selectedId = null;
    notifyListeners();
  }

  /// Template for the armed preset: kind, style, and default size for steps.
  Layer? get drawTemplate {
    final i = drawPreset;
    if (i == null) return null;
    final p = drawPresets[i];
    final side = math.max(srcSize.width, srcSize.height);
    var t = Layer(id: '', kind: p.kind, rect: Rect.fromLTWH(0, 0, side * 0.045, side * 0.045)).withStyleOf(drawStyle);
    if (p.kind == LayerKind.step) {
      final used = doc.layers.where((l) => l.kind == LayerKind.step).map((l) => l.number);
      t = t.copyWith(number: used.fold<int>(0, math.max) + 1);
    }
    return p.make?.call(t) ?? t;
  }

  /// Live preview of a layer being drawn (added on first call, replaced after).
  void previewDrawn(Layer l) {
    final exists = doc.layers.any((x) => x.id == l.id);
    selectedId = l.id;
    set(
      doc.copyWith(layers: exists ? [for (final x in doc.layers) x.id == l.id ? l : x] : [...doc.layers, l]),
      commit: false,
    );
  }

  void cancelDrawn() {
    selectedId = null;
    history.undo(); // drops the uncommitted preview
    _changed(doc);
  }

  /// Change the style of the next drawings and of the selected drawing.
  void setStyle(Layer Function(Layer) f, {bool commit = true}) {
    drawStyle = f(drawStyle);
    final l = selected;
    if (l != null && l.isShape) {
      updateLayer(f(l), commit: commit);
    } else {
      notifyListeners();
    }
  }

  void duplicateSelected() {
    final l = selected;
    if (l == null) return;
    final d = math.max(l.rect.width, l.rect.height) * 0.08 + 10;
    final copy = l.copyWith(id: DateTime.now().microsecondsSinceEpoch.toString(), rect: l.rect.shift(Offset(d, d)));
    selectedId = copy.id;
    set(doc.copyWith(layers: [...doc.layers, copy]));
  }

  /// Move the selected layer in the stack: +1 up, -1 down, large values to the top/bottom.
  void reorderSelected(int delta) {
    final i = doc.layers.indexWhere((l) => l.id == selectedId);
    if (i < 0) return;
    final list = [...doc.layers];
    final l = list.removeAt(i);
    list.insert((i + delta).clamp(0, list.length), l);
    set(doc.copyWith(layers: list));
  }

  /// Align the selected layer's (rotated) bounds to the photo: x/y in -1 (left/top), 0 (centre), 1, or null to keep.
  void alignSelected({double? x, double? y}) {
    final l = selected;
    if (l == null) return;
    final area = doc.cropRect(srcSize), b = l.bounds;
    double pos(double? a, double lo, double hi, double half, double cur) =>
        a == null ? cur : (a < 0 ? lo + half : (a > 0 ? hi - half : (lo + hi) / 2));
    final c = Offset(
      pos(x, area.left, area.right, b.width / 2, l.rect.center.dx),
      pos(y, area.top, area.bottom, b.height / 2, l.rect.center.dy),
    );
    updateLayer(l.copyWith(rect: l.rect.shift(c - l.rect.center)));
  }

  void deleteSelected() {
    final id = selectedId;
    if (id == null) return;
    selectedId = null;
    set(doc.copyWith(layers: doc.layers.where((l) => l.id != id).toList()));
  }

  // ---------- background removal ----------

  /// Images for the matte / background / image layers kept in [history] (projects, or a photo seen before).
  Future<void> _loadAssetImages() async {
    final m = history.matte, bg = history.background;
    if (m != null) _matte = await matteImage(m);
    if (bg != null) _background = await _decode(bg);
    for (final MapEntry(:key, :value) in history.images.entries) {
      _images[key] = await _decode(value);
    }
    if (_disposed) return;
    _sources
      ..matte = _matte
      ..background = _background
      ..images = _images;
    notifyListeners();
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final d = await rs.decodeImage(bytes: bytes);
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(d.rgba, d.width, d.height, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }

  /// Runs the model once per photo (a few seconds), then turns the cutout on.
  Future<void> removeBackground() async {
    if (segmenting) return;
    segmenting = true;
    notifyListeners();
    try {
      final m = history.matte ??= await segment(_proxy);
      if (_disposed) return;
      _matte ??= await matteImage(m);
      if (_disposed) return;
      _sources.matte = _matte;
      set(doc.copyWith(cutout: doc.cutout ?? const Cutout()));
    } finally {
      segmenting = false;
      if (!_disposed) notifyListeners();
    }
  }

  void setCutoutBg(int bg) {
    final cut = doc.cutout;
    if (cut != null) set(doc.copyWith(cutout: cut.copyWith(bg: bg)));
  }

  /// New background picture (any decodable image), drawn covering the crop.
  Future<void> setBackgroundImage(Uint8List bytes) async {
    final img = await _decode(bytes);
    if (_disposed) return img.dispose();
    _background?.dispose();
    _background = img;
    history.background = bytes;
    _sources.background = img;
    setCutoutBg(cutoutImage);
  }

  List<MaskStroke> _strokeBase = const [];

  void beginStroke() => _strokeBase = doc.cutout?.strokes ?? const [];

  /// Live brush stroke through [points] (source pixels); [commit] ends it.
  void brush(List<Offset> points, {bool commit = false}) {
    final cut = doc.cutout;
    if (cut == null || points.isEmpty) return;
    final s = MaskStroke(keep: brushKeep, radius: brushRadius, points: List.of(points));
    set(
      doc.copyWith(cutout: cut.copyWith(strokes: [..._strokeBase, s])),
      commit: commit,
    );
  }

  void setBrush({bool? keep, double? size}) {
    brushKeep = keep ?? brushKeep;
    brushSize = size ?? brushSize;
    notifyListeners();
  }

  // ---------- image layers ----------

  /// Adds [bytes] as a picture layer fitted in [fraction] of the crop, centred (staggered when several).
  Future<void> addImageLayer(Uint8List bytes, {double fraction = 0.5}) async {
    final img = await _decode(bytes);
    if (_disposed) return img.dispose();
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    history.images[id] = bytes;
    _images[id] = img;
    final area = doc.cropRect(srcSize);
    final k = math.min(area.width * fraction / img.width, area.height * fraction / img.height);
    final n = doc.layers.where((l) => l.kind == LayerKind.image).length;
    final shift = Offset(1, 1) * (area.shortestSide * 0.04 * (n % 5));
    selectedId = id;
    set(
      doc.copyWith(
        layers: [
          ...doc.layers,
          Layer(
            id: id,
            kind: LayerKind.image,
            asset: id,
            rect: Rect.fromCenter(center: area.center + shift, width: img.width * k, height: img.height * k),
          ),
        ],
      ),
    );
  }

  void clearStrokes() => set(doc.copyWith(cutout: doc.cutout?.copyWith(strokes: const [])));

  void restoreBackground() => set(doc.copyWith(cutout: null));

  @override
  void dispose() {
    _disposed = true;
    _matte?.dispose();
    _background?.dispose();
    for (final i in _images.values) {
      i.dispose();
    }
    _sources.dispose();
    _proxy.dispose();
    super.dispose();
  }
}
