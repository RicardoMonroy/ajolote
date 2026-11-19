import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/edit.dart';
import '../model/photo.dart';
import '../model/project.dart';
import '../src/rust/api/export.dart' as rx;
import '../src/rust/api/imaging.dart' as rs;
import 'render.dart';
import 'ui_mode.dart';

const exportFormats = {
  'jpg': 'JPG — fotos',
  'webp': 'WebP — web, más ligero que JPG',
  'avif': 'AVIF — el más ligero (lento)',
  'png': 'PNG — sin pérdida, transparencia',
  'pdf': 'PDF — para imprimir o enviar',
  'tiff': 'TIFF',
  'bmp': 'BMP',
  'gif': 'GIF',
  'ico': 'ICO — ícono (máx. 256×256)',
  projectExtension: 'Proyecto de Ajolote (se puede seguir editando)',
};

const exportMime = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'webp': 'image/webp',
  'avif': 'image/avif',
  'pdf': 'application/pdf',
  'bmp': 'image/bmp',
  'tiff': 'image/tiff',
  'gif': 'image/gif',
  'ico': 'image/x-icon',
  projectExtension: 'application/zip',
};

/// Formats that keep transparency (the others flatten it on white).
const alphaFormats = {'png', 'webp', 'avif', 'tiff', 'gif', 'ico', projectExtension};

/// Android: one tap instead of format + quality (label, format, quality, hint).
const _simplePresets = [
  ('Alta', 'jpg', 92, 'JPG, casi sin pérdida'),
  ('Normal', 'jpg', 82, 'JPG, para compartir'),
  ('Ligera', 'webp', 72, 'WebP, la más pequeña'),
  ('PNG', 'png', 100, 'Sin pérdida, con transparencia'),
];

const _lossy = {'jpg', 'webp', 'avif', 'pdf'};
const _previewable = {'jpg', 'webp', 'png', 'tiff', 'bmp', 'gif', 'ico'};

/// Bytes to save and their extension; [bytes] is null for a project (the caller packs it).
/// [share]: send to another app (Android share sheet) instead of saving a file.
typedef ExportResult = ({Uint8List? bytes, String format, bool share});

/// The system share sheet takes files everywhere but Linux.
bool get canShareFiles => !Platform.isLinux;

Future<ui.Image> _uiImage(Uint8List rgba, int w, int h) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

class ExportDialog extends StatefulWidget {
  const ExportDialog({
    super.key,
    required this.original,
    required this.doc,
    this.matte,
    this.background,
    this.images = const {},
    required this.originalSize,
    required this.initialFormat,
  });

  final ui.Image original;
  final EditDoc doc;
  final ui.Image? matte, background; // background removal inputs
  final Map<String, ui.Image> images; // image layers
  final int originalSize; // bytes of the opened file
  final String initialFormat;

  @override
  State<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<ExportDialog> {
  late String _format = simpleUi
      ? (widget.initialFormat == 'png' ? 'png' : 'jpg')
      : (exportFormats.containsKey(widget.initialFormat) ? widget.initialFormat : 'jpg');
  late double _quality = simpleUi ? 82 : 85;
  bool _lossless = false; // WebP
  bool _optimizePng = true;
  bool _useTarget = false;
  final _targetKb = TextEditingController(text: '500');

  rx.Rendered? _rendered;
  ui.Image? _before, _after;
  Uint8List? _bytes;
  int? _usedQuality;
  bool _fits = true;
  bool _busy = true;
  String? _error;
  int _token = 0;
  Timer? _debounce;
  double _split = 0.5;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      final (rgba, w, h) = await renderFull(
        widget.original,
        widget.doc,
        matte: widget.matte,
        background: widget.background,
        images: widget.images,
      );
      final before = await _uiImage(rgba, w, h);
      if (!mounted) return before.dispose();
      setState(() {
        _rendered = rx.Rendered(rgba: rgba, width: w, height: h);
        _before = before;
      });
      _encode();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _targetKb.dispose();
    _rendered?.dispose();
    _before?.dispose();
    _after?.dispose();
    super.dispose();
  }

  rx.EncodeOptions get _opts => rx.EncodeOptions(
    format: _format,
    quality: _format == 'webp' && _lossless ? 100 : _quality.round(),
    optimizePng: _optimizePng,
  );

  void _changed() {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _encode);
  }

  Future<void> _encode() async {
    final r = _rendered;
    if (r == null || _format == projectExtension) {
      setState(() => _busy = false);
      return;
    }
    final token = ++_token;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Uint8List bytes;
      int? used;
      var fits = true;
      final kb = int.tryParse(_targetKb.text);
      if (_useTarget && _lossy.contains(_format) && kb != null && kb > 0) {
        final t = await r.encodeToSize(opts: _opts, maxBytes: BigInt.from(kb * 1024));
        (bytes, used, fits) = (t.bytes, t.quality, t.fits);
      } else {
        bytes = await r.encode(opts: _opts);
      }
      ui.Image? after;
      if (_previewable.contains(_format)) {
        final d = await rs.decodeImage(bytes: bytes);
        after = await _uiImage(d.rgba, d.width, d.height);
      }
      if (token != _token || !mounted) return after?.dispose();
      _after?.dispose();
      setState(() {
        _bytes = bytes;
        _after = after;
        _usedQuality = used;
        _fits = fits;
        _busy = false;
      });
    } catch (e) {
      if (token == _token && mounted) {
        setState(() {
          _busy = false;
          _bytes = null;
          _error = '$e';
        });
      }
    }
  }

  String _sizeLine() {
    final b = _bytes;
    if (_format == projectExtension) return 'Guarda el original y todas las ediciones.';
    if (b == null) return _busy ? 'Calculando…' : '';
    final pct = ((b.length / widget.originalSize - 1) * 100).round();
    final sign = pct > 0 ? '+' : '';
    return '${formatBytes(b.length)}  ·  original ${formatBytes(widget.originalSize)} ($sign$pct %)';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = _rendered;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final settings = ListView(
      padding: const EdgeInsets.all(16),
      shrinkWrap: !wide,
      children: [
        if (simpleUi) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, format, quality, hint) in _simplePresets)
                Tooltip(
                  message: hint,
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _format == format && (format == 'png' || _quality.round() == quality),
                    onSelected: (_) {
                      _format = format;
                      _quality = quality.toDouble();
                      _changed();
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _simplePresets
                    .where((p) => p.$2 == _format && (p.$2 == 'png' || p.$3 == _quality.round()))
                    .firstOrNull
                    ?.$4 ??
                '',
            style: t.bodySmall,
          ),
        ] else ...[
          DropdownButtonFormField<String>(
            initialValue: _format,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Formato', border: OutlineInputBorder()),
            items: [for (final e in exportFormats.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) {
              _format = v!;
              _changed();
            },
          ),
          const SizedBox(height: 12),
          if (_format == 'webp')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Sin pérdida'),
              value: _lossless,
              onChanged: (v) {
                _lossless = v;
                _changed();
              },
            ),
          if (_lossy.contains(_format) && !(_format == 'webp' && _lossless)) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Peso máximo'),
              subtitle: const Text('Busca la mejor calidad que quepa'),
              value: _useTarget,
              onChanged: (v) {
                _useTarget = v;
                _changed();
              },
            ),
            if (_useTarget)
              TextField(
                controller: _targetKb,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Peso máximo',
                  suffixText: 'KB',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => _changed(),
              )
            else ...[
              Text('Calidad: ${_quality.round()}'),
              Slider(
                value: _quality,
                min: 10,
                max: 100,
                divisions: 90,
                onChanged: (v) => setState(() => _quality = v),
                onChangeEnd: (_) => _changed(),
              ),
            ],
          ],
        ],
        if (_format == 'png' && !simpleUi)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Optimizar'),
            subtitle: const Text('Más pequeño, sin perder calidad; tarda un poco más'),
            value: _optimizePng,
            onChanged: (v) {
              _optimizePng = v;
              _changed();
            },
          ),
        const Divider(height: 24),
        if (r != null) Text('${r.width} × ${r.height} px', style: t.bodyMedium),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(child: Text(_sizeLine(), style: t.titleSmall)),
            if (_busy) const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        ),
        if (_usedQuality != null && _useTarget)
          Text(
            _fits ? 'Calidad usada: $_usedQuality' : 'No cabe ni con calidad 5: reduce el tamaño en Tamaño.',
            style: t.bodySmall?.copyWith(color: _fits ? null : Theme.of(context).colorScheme.error),
          ),
        if (_error != null) Text(_error!, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 8),
        if (widget.doc.cutout?.bg == cutoutTransparent && !alphaFormats.contains(_format))
          Text(
            '${_format.toUpperCase()} no guarda transparencia: el fondo saldrá blanco. Usa PNG o WebP.',
            style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
        Text('Al exportar se eliminan los metadatos (EXIF y ubicación GPS).', style: t.bodySmall),
      ],
    );

    final preview = _Compare(before: _before, after: _after, split: _split, onSplit: (v) => setState(() => _split = v));

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 1100,
        height: 720,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(
                children: [
                  Expanded(child: Text('Exportar', style: t.titleLarge)),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
                ],
              ),
            ),
            Expanded(
              child: wide
                  ? Row(
                      children: [
                        Expanded(child: preview),
                        SizedBox(width: 340, child: settings),
                      ],
                    )
                  : Column(
                      children: [
                        Expanded(child: preview),
                        Flexible(child: settings),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              // Wraps to two lines on narrow phones instead of overflowing.
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                overflowAlignment: OverflowBarAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
                  if (canShareFiles && _format != projectExtension)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Compartir'),
                      onPressed: _busy || _bytes == null
                          ? null
                          : () => Navigator.pop<ExportResult>(context, (bytes: _bytes, format: _format, share: true)),
                    ),
                  FilledButton.icon(
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Guardar'),
                    onPressed: _format == projectExtension
                        ? () => Navigator.pop<ExportResult>(context, (bytes: null, format: _format, share: false))
                        : (_busy || _bytes == null
                              ? null
                              : () => Navigator.pop<ExportResult>(context, (
                                  bytes: _bytes,
                                  format: _format,
                                  share: false,
                                ))),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Before (left of the divider) / after (right), zoomable together.
class _Compare extends StatelessWidget {
  const _Compare({required this.before, required this.after, required this.split, required this.onSplit});
  final ui.Image? before, after;
  final double split;
  final ValueChanged<double> onSplit;

  @override
  Widget build(BuildContext context) {
    final b = before;
    if (b == null) return const Center(child: CircularProgressIndicator());
    final a = after;
    final size = Size(b.width.toDouble(), b.height.toDouble());
    return ColoredBox(
      color: Colors.black26,
      child: Column(
        children: [
          Expanded(
            child: InteractiveViewer(
              maxScale: 16,
              minScale: 0.5,
              child: Center(
                child: FittedBox(
                  child: SizedBox.fromSize(
                    size: size,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: RawImage(image: a ?? b, filterQuality: FilterQuality.medium),
                        ),
                        if (a != null)
                          Positioned.fill(
                            child: ClipRect(
                              clipper: _LeftClip(split),
                              child: RawImage(image: b, filterQuality: FilterQuality.medium),
                            ),
                          ),
                        if (a != null)
                          Positioned(
                            left: size.width * split - size.width / 600,
                            top: 0,
                            bottom: 0,
                            width: size.width / 300,
                            child: const ColoredBox(color: Colors.white),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (a != null)
            Row(
              children: [
                const Padding(padding: EdgeInsets.only(left: 12), child: Text('Antes')),
                Expanded(
                  child: Slider(value: split, onChanged: onSplit),
                ),
                const Padding(padding: EdgeInsets.only(right: 12), child: Text('Después')),
              ],
            )
          else
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Vista previa del resultado no disponible para este formato.'),
            ),
        ],
      ),
    );
  }
}

class _LeftClip extends CustomClipper<Rect> {
  _LeftClip(this.split);
  final double split;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * split, size.height);

  @override
  bool shouldReclip(_LeftClip old) => old.split != split;
}
