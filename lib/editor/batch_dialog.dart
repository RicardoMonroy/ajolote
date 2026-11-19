import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../model/batch.dart';
import '../model/edit.dart';
import '../model/photo.dart';
import '../model/project.dart';
import '../src/rust/api/export.dart' as rx;
import '../src/rust/api/imaging.dart' as rs;
import 'export_dialog.dart';
import 'render.dart';
import 'segmenter.dart';

Future<ui.Image> _decode(Uint8List bytes) async {
  final d = await rs.decodeImage(bytes: bytes);
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(d.rgba, d.width, d.height, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

/// Edits and encodes one photo of a batch. With [exact] the doc is used as is (the photo it was made on).
Future<Uint8List> processBatchPhoto(
  Uint8List bytes, {
  required EditDoc from,
  required ui.Size fromSrc,
  required BatchParts parts,
  required rx.EncodeOptions opts,
  bool exact = false,
  int? maxSide,
  int? maxBytes,
  ui.Image? background,
  Map<String, ui.Image> images = const {},
}) async {
  final img = await _decode(bytes);
  ui.Image? matte;
  try {
    final src = ui.Size(img.width.toDouble(), img.height.toDouble());
    var doc = exact ? from : transferDoc(from, fromSrc, src, parts);
    if (maxSide != null) doc = limitSide(doc, src, maxSide);
    if (doc.cutout != null) {
      final proxy = downscale(img, previewMaxSide);
      try {
        matte = await matteImage(await segment(proxy));
      } finally {
        proxy.dispose();
      }
    }
    final (rgba, w, h) = await renderFull(img, doc, matte: matte, background: background, images: images);
    final r = rx.Rendered(rgba: rgba, width: w, height: h);
    try {
      return maxBytes == null
          ? await r.encode(opts: opts)
          : (await r.encodeToSize(opts: opts, maxBytes: BigInt.from(maxBytes))).bytes;
    } finally {
      r.dispose();
    }
  } finally {
    img.dispose();
    matte?.dispose();
  }
}

/// Applies the current photo's edit to every photo of the tab and saves them to a folder.
class BatchDialog extends StatefulWidget {
  const BatchDialog({
    super.key,
    required this.photos,
    required this.current,
    required this.doc,
    required this.srcSize,
    this.backgroundBytes,
    this.images = const {},
  });

  final List<Photo> photos;
  final Photo current;
  final EditDoc doc;
  final ui.Size srcSize;
  final Uint8List? backgroundBytes;
  final Map<String, ui.Image> images;

  @override
  State<BatchDialog> createState() => _BatchDialogState();
}

class _BatchDialogState extends State<BatchDialog> {
  late final _doc = widget.doc;
  late bool _adjust = _doc.adjust.isNotEmpty;
  late bool _geometry = _hasGeometry;
  late bool _layers = _doc.layers.isNotEmpty;
  late bool _cutout = _doc.cutout != null;
  late String _format = _doc.cutout?.bg == cutoutTransparent ? 'png' : 'jpg';
  double _quality = 85;
  final _maxSide = TextEditingController();
  final _maxKb = TextEditingController();
  final _suffix = TextEditingController();
  late String? _dir = switch (widget.current.path) {
    final path? => p.join(p.dirname(path), 'ajolote'),
    null => null,
  };

  bool _running = false, _cancel = false, _done = false;
  int _index = 0;
  final _errors = <String>[];

  bool get _hasGeometry =>
      _doc.quarterTurns != 0 ||
      _doc.flipH ||
      _doc.flipV ||
      _doc.angle != 0 ||
      _doc.crop != null ||
      _doc.outputSize != null ||
      _doc.frameAspect != null;

  static const _lossyFormats = {'jpg', 'webp', 'avif', 'pdf'};

  @override
  void dispose() {
    _maxSide.dispose();
    _maxKb.dispose();
    _suffix.dispose();
    super.dispose();
  }

  Future<void> _pickDir() async {
    // Desktop only (batch is not offered on Android), so the URI is always a file path.
    final d = await FilePicker.pickDirectory(dialogTitle: 'Carpeta de destino');
    if (d != null) setState(() => _dir = d.toFilePath());
  }

  Future<void> _run() async {
    final dir = _dir;
    if (dir == null) return;
    setState(() {
      _running = true;
      _errors.clear();
      _index = 0;
    });
    final parts = BatchParts(adjust: _adjust, geometry: _geometry, layers: _layers, cutout: _cutout);
    final opts = rx.EncodeOptions(format: _format, quality: _quality.round(), optimizePng: true);
    final maxSide = int.tryParse(_maxSide.text);
    final kb = int.tryParse(_maxKb.text);
    ui.Image? bg;
    try {
      await Directory(dir).create(recursive: true);
      if (_cutout && _doc.cutout?.bg == cutoutImage && widget.backgroundBytes != null) {
        bg = await _decode(widget.backgroundBytes!);
      }
      for (final (i, photo) in widget.photos.indexed) {
        if (_cancel || !mounted) break;
        setState(() => _index = i);
        try {
          final bytes = await processBatchPhoto(
            await originalBytes(photo),
            from: _doc,
            fromSrc: widget.srcSize,
            parts: parts,
            opts: opts,
            exact: photo == widget.current,
            maxSide: maxSide != null && maxSide > 0 ? maxSide : null,
            maxBytes: kb != null && kb > 0 && _lossyFormats.contains(_format) ? kb * 1024 : null,
            background: bg,
            images: widget.images,
          );
          final out = batchOutputPath(dir, photo.name, _suffix.text, _format, (f) => File(f).existsSync());
          await File(out).writeAsBytes(bytes, flush: true);
        } catch (e) {
          _errors.add('${photo.name}: $e');
        }
      }
    } catch (e) {
      _errors.add('$e');
    } finally {
      bg?.dispose();
    }
    if (mounted) {
      setState(() {
        _running = false;
        _done = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final n = widget.photos.length;
    return AlertDialog(
      title: Text('Procesar $n fotos'),
      content: SizedBox(
        width: 460,
        child: _running || _done ? _progress(t, n) : _form(t),
      ),
      actions: [
        if (_running)
          TextButton(
            onPressed: _cancel ? null : () => setState(() => _cancel = true),
            child: Text(_cancel ? 'Deteniendo…' : 'Detener'),
          )
        else ...[
          TextButton(onPressed: () => Navigator.pop(context), child: Text(_done ? 'Cerrar' : 'Cancelar')),
          if (!_done) FilledButton(onPressed: _dir == null ? null : _run, child: const Text('Procesar')),
        ],
      ],
    );
  }

  Widget _progress(TextTheme t, int n) {
    final finished = _done ? (_cancel ? _index : n) : _index;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(value: _done ? 1 : _index / n),
        const SizedBox(height: 12),
        Text(
          _done
              ? '${_cancel ? 'Detenido' : 'Listo'}: ${finished - _errors.length} de $n guardadas en $_dir'
              : '${_index + 1} de $n · ${widget.photos[_index].name}',
        ),
        if (_errors.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Con error (${_errors.length}):', style: t.titleSmall),
          for (final e in _errors.take(8)) Text(e, style: t.bodySmall),
        ],
      ],
    );
  }

  Widget _form(TextTheme t) {
    Widget check(String label, bool value, bool enabled, ValueChanged<bool> on) => CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      value: enabled && value,
      onChanged: enabled ? (v) => setState(() => on(v!)) : null,
    );
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Copiar la edición de «${widget.current.name}» a todas:', style: t.titleSmall),
          check('Ajustes y filtros', _adjust, _doc.adjust.isNotEmpty, (v) => _adjust = v),
          check('Recorte, giro y tamaño', _geometry, _hasGeometry, (v) => _geometry = v),
          check('Textos y dibujos', _layers, _doc.layers.isNotEmpty, (v) => _layers = v),
          check('Quitar fondo (unos segundos por foto)', _cutout, _doc.cutout != null, (v) => _cutout = v),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _format,
                  decoration: const InputDecoration(labelText: 'Formato'),
                  items: [
                    for (final e in exportFormats.entries)
                      if (e.key != projectExtension) DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() => _format = v!),
                ),
              ),
            ],
          ),
          if (_lossyFormats.contains(_format))
            Row(
              children: [
                const Text('Calidad'),
                Expanded(
                  child: Slider(
                    value: _quality,
                    min: 5,
                    max: 100,
                    divisions: 19,
                    label: _quality.round().toString(),
                    onChanged: (v) => setState(() => _quality = v),
                  ),
                ),
                Text(_quality.round().toString()),
              ],
            ),
          Row(
            children: [
              Expanded(child: _number(_maxSide, 'Lado largo máx. (px)')),
              const SizedBox(width: 12),
              if (_lossyFormats.contains(_format)) Expanded(child: _number(_maxKb, 'Peso máx. (KB)')),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _suffix,
            decoration: const InputDecoration(labelText: 'Agregar al nombre (opcional)', hintText: '_web'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(_dir ?? 'Elige una carpeta', overflow: TextOverflow.ellipsis, style: t.bodySmall),
              ),
              TextButton.icon(onPressed: _pickDir, icon: const Icon(Icons.folder_open), label: const Text('Carpeta…')),
            ],
          ),
          Text('Nunca se sobrescribe: si el nombre existe se agrega (2), (3)…', style: t.bodySmall),
        ],
      ),
    );
  }

  Widget _number(TextEditingController c, String label) => TextField(
    controller: c,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(labelText: label, hintText: 'sin límite'),
  );
}
