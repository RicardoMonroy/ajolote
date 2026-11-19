import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../src/rust/api/imaging.dart' as rs;

/// Built-in SVG stickers: `assets/stickers/<category>/<name>.svg` (made by tool/make_stickers.py).
const stickerCategories = {'caras': 'Caras', 'divertidos': 'Divertidos', 'utiles': 'Útiles'};

/// File names whose display name needs an accent or a space.
const _names = {
  'guino': 'Guiño',
  'corazon': 'Corazón',
  'arcoiris': 'Arcoíris',
  'llorar_de_risa': 'Llorar de risa',
  'flecha_curva': 'Flecha curva',
  'ubicacion': 'Ubicación',
  'dialogo': 'Diálogo',
};

String stickerName(String asset) {
  final file = asset.split('/').last.replaceAll('.svg', '');
  final n = _names[file] ?? file.replaceAll('_', ' ');
  return n[0].toUpperCase() + n.substring(1);
}

Future<Map<String, List<String>>>? _all;

/// Sticker asset paths by category, in [stickerCategories] order.
Future<Map<String, List<String>>> stickers() => _all ??= () async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final list = manifest.listAssets().where((a) => a.startsWith('assets/stickers/') && a.endsWith('.svg')).toList()
    ..sort();
  return {for (final cat in stickerCategories.keys) cat: list.where((a) => a.split('/')[2] == cat).toList()};
}();

final _thumbs = <String, Future<Uint8List>>{};

Future<Uint8List> stickerBytes(String asset) async => (await rootBundle.load(asset)).buffer.asUint8List();

/// Grid of stickers with category tabs; [onPick] gets the SVG bytes.
class StickerPicker extends StatefulWidget {
  const StickerPicker({super.key, required this.onPick, this.tile = 52});
  final ValueChanged<Uint8List> onPick;
  final double tile;

  @override
  State<StickerPicker> createState() => _StickerPickerState();
}

class _StickerPickerState extends State<StickerPicker> {
  static String _category = stickerCategories.keys.first; // remembered while the app runs

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder(
      future: stickers(),
      builder: (context, snap) {
        final items = snap.data?[_category] ?? const <String>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                for (final MapEntry(:key, :value) in stickerCategories.entries)
                  ButtonSegment(value: key, label: Text(value)),
              ],
              selected: {_category},
              onSelectionChanged: (s) => setState(() => _category = s.first),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in items)
                  Tooltip(
                    message: stickerName(a),
                    child: Material(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () async => widget.onPick(await stickerBytes(a)),
                        child: SizedBox.square(
                          dimension: widget.tile,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: FutureBuilder(
                              future: _thumbs.putIfAbsent(
                                a,
                                () => stickerBytes(a).then((b) => rs.thumbnail(bytes: b, maxSide: 128)),
                              ),
                              builder: (_, s) => s.hasData
                                  ? Image.memory(s.data!, semanticLabel: stickerName(a))
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
