import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/photo.dart';
import '../model/presets.dart';
import '../src/rust/api/imaging.dart' as rs;

/// Blank canvas (PNG) for a composition: images are then added as layers on top.
Future<Photo> newCanvas(int width, int height, int argb) async {
  final px = [(argb >> 16) & 255, (argb >> 8) & 255, argb & 255, (argb >> 24) & 255];
  final rgba = Uint8List(width * height * 4);
  for (var i = 0; i < rgba.length; i += 4) {
    rgba.setAll(i, px);
  }
  final png = await rs.encodeImage(rgba: rgba, width: width, height: height, format: 'png', quality: 90);
  return Photo(name: 'Composición $width×$height.png', read: () async => png);
}

/// Picks the canvas size and colour. Returns the canvas photo, or null if cancelled.
class CompositionDialog extends StatefulWidget {
  const CompositionDialog({super.key});

  @override
  State<CompositionDialog> createState() => _CompositionDialogState();
}

class _CompositionDialogState extends State<CompositionDialog> {
  static const _sizes = [
    SizePreset('Full HD horizontal', 1920, 1080),
    SizePreset('A4 vertical (300 ppp)', 2480, 3508),
    ...socialPresets,
  ];
  static const _colors = [0xFFFFFFFF, 0xFF000000, 0x00000000, 0xFF1E1E24, 0xFFF4A6B8, 0xFF2EC4B6, 0xFFFFD60A];

  final _w = TextEditingController(text: '1920'), _h = TextEditingController(text: '1080');
  int _color = 0xFFFFFFFF;
  bool _busy = false;

  @override
  void dispose() {
    _w.dispose();
    _h.dispose();
    super.dispose();
  }

  int? get _width => int.tryParse(_w.text);
  int? get _height => int.tryParse(_h.text);
  bool get _valid => [_width, _height].every((v) => v != null && v > 0 && v <= 12000);

  Future<void> _create() async {
    setState(() => _busy = true);
    final photo = await newCanvas(_width!, _height!, _color);
    if (mounted) Navigator.pop(context, photo);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget num(TextEditingController c, String label) => Expanded(
      child: TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label, suffixText: 'px'),
        onChanged: (_) => setState(() {}),
      ),
    );
    return AlertDialog(
      title: const Text('Nueva composición'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownMenu<SizePreset>(
              label: const Text('Tamaño'),
              expandedInsets: EdgeInsets.zero,
              dropdownMenuEntries: [for (final s in _sizes) DropdownMenuEntry(value: s, label: s.label)],
              onSelected: (s) => setState(() {
                if (s == null) return;
                _w.text = '${s.width}';
                _h.text = '${s.height}';
              }),
            ),
            const SizedBox(height: 12),
            Row(children: [num(_w, 'Ancho'), const SizedBox(width: 12), num(_h, 'Alto')]),
            const SizedBox(height: 16),
            const Text('Fondo'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final col in _colors)
                  Tooltip(
                    message: col == 0 ? 'Transparente' : '',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() => _color = col),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: col == 0 ? null : Color(col),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: col == _color ? scheme.primary : Colors.white24,
                            width: col == _color ? 3 : 1,
                          ),
                        ),
                        child: col == 0 ? const Icon(Icons.grid_4x4, size: 16) : null,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Después, en Editar → Imagen, agrega las fotos que quieras combinar.'),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _valid && !_busy ? _create : null, child: const Text('Crear')),
      ],
    );
  }
}
