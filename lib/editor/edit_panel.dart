import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/edit.dart';
import '../model/presets.dart';
import 'editor_controller.dart';
import 'stickers.dart';
import 'ui_mode.dart';

const _tools = [
  (EditTool.adjust, Icons.tune, 'Ajustes'),
  (EditTool.filters, Icons.auto_awesome, 'Filtros'),
  (EditTool.crop, Icons.crop_rotate, 'Recortar'),
  (EditTool.retouch, Icons.blur_on, 'Retoque'),
  (EditTool.text, Icons.title, 'Texto'),
  (EditTool.draw, Icons.draw_outlined, 'Dibujar'),
  (EditTool.image, Icons.add_photo_alternate_outlined, 'Imagen'),
  (EditTool.background, Icons.auto_fix_high, 'Fondo'),
  (EditTool.size, Icons.photo_size_select_large, 'Tamaño'),
];

/// Android: the few tools most people need, in the order they usually use them.
const _simpleTools = [
  (EditTool.crop, Icons.crop_rotate, 'Recortar'),
  (EditTool.adjust, Icons.tune, 'Ajustes'),
  (EditTool.background, Icons.auto_fix_high, 'Fondo'),
  (EditTool.draw, Icons.draw_outlined, 'Dibujar'),
  (EditTool.text, Icons.title, 'Texto'),
  (EditTool.image, Icons.emoji_emotions_outlined, 'Stickers'),
  (EditTool.size, Icons.photo_size_select_large, 'Tamaño'),
];

/// Simple adjustments and drawing presets (by label) for Android.
const _simpleAdjust = {'brightness', 'contrast', 'saturation', 'temperature'};
const _simpleDraw = {'Flecha', 'Rectángulo', 'Elipse', 'Lápiz', 'Resaltador', 'Paso numerado'};

/// Tool selector + the selected tool's controls.
class EditPanel extends StatelessWidget {
  const EditPanel({super.key, required this.c});
  final EditorController c;

  @override
  Widget build(BuildContext context) {
    final tools = simpleUi ? _simpleTools : _tools;
    final tool = tools.where((e) => e.$1 == c.tool).firstOrNull?.$1 ?? tools.first.$1;
    final content = Expanded(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!simpleUi) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    tools.firstWhere((e) => e.$1 == tool).$3,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (tool == EditTool.adjust)
                  IconButton(
                    tooltip: 'Restablecer ajustes',
                    icon: const Icon(Icons.restart_alt),
                    onPressed: c.doc.adjust.isEmpty ? null : () => c.set(c.doc.copyWith(adjust: const {})),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          ...switch (tool) {
            EditTool.adjust => _adjust(),
            EditTool.filters => _filters(),
            EditTool.crop => _crop(),
            EditTool.retouch => _retouch(),
            EditTool.text => _text(context),
            EditTool.draw => _draw(context),
            EditTool.background => _background(context),
            EditTool.image => _image(context),
            EditTool.size => [
              _PresetPicker(c: c),
              if (!simpleUi) ...[const Divider(height: 32), _SizeForm(key: ValueKey(c.doc.outSize(c.srcSize)), c: c)],
            ],
          },
        ],
      ),
    );
    if (simpleUi) {
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        child: Column(children: [content, const Divider(height: 1), _simpleBar(context, tool)]),
      );
    }
    // Desktop: controls, then a labelled tool rail along the right edge.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: Column(children: [content])),
        const VerticalDivider(width: 1),
        _rail(context, tool),
      ],
    );
  }

  Widget _rail(BuildContext context, EditTool tool) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 72,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            for (final (t, icon, label) in _tools)
              Tooltip(
                message: label,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => c.setTool(t),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 48,
                          height: 30,
                          decoration: BoxDecoration(
                            color: t == tool ? scheme.primary.withValues(alpha: 0.18) : null,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: _badged(
                            context,
                            Icon(icon, size: 20, color: t == tool ? scheme.primary : scheme.onSurfaceVariant),
                            c.edited(t),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: t == tool ? FontWeight.w600 : FontWeight.w400,
                            color: t == tool ? scheme.onSurface : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Android: labelled tool buttons along the bottom, big enough for a thumb.
  Widget _simpleBar(BuildContext context, EditTool tool) {
    final scheme = Theme.of(context).colorScheme;
    // Share the panel's width (bottom on phones, side on tablets); scroll only when very narrow.
    return LayoutBuilder(
      builder: (context, box) =>
          _simpleButtons(context, scheme, tool, math.max(56.0, box.maxWidth / _simpleTools.length)),
    );
  }

  Widget _simpleButtons(BuildContext context, ColorScheme scheme, EditTool tool, double w) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (t, icon, label) in _simpleTools)
            InkWell(
              onTap: () => c.setTool(t),
              child: SizedBox(
                width: w,
                height: 64,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _badged(context, Icon(icon, color: t == tool ? scheme.primary : null), c.edited(t)),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      style: TextStyle(fontSize: 12, color: t == tool ? scheme.primary : scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _slider(String key, String label, {double min = -1}) {
    final v = c.doc.value(key);
    void reset() => c.set(c.doc.withValue(key, 0));
    final slider = Slider(
      value: v,
      min: min,
      max: 1,
      onChanged: (x) => c.set(c.doc.withValue(key, x), commit: false),
      onChangeEnd: (_) => c.commit(),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: simpleUi ? 0 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Double-click the label to reset (as in Lightroom).
          GestureDetector(
            onDoubleTap: v == 0 ? null : reset,
            child: Row(
              children: [
                Expanded(child: Text(label)),
                if (v != 0)
                  IconButton(
                    tooltip: 'Restablecer',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    icon: const Icon(Icons.restart_alt),
                    onPressed: reset,
                  ),
                SizedBox(
                  width: 36,
                  child: Builder(
                    builder: (context) => Text(
                      (v * 100).round().toString(),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: v == 0 ? Theme.of(context).colorScheme.onSurfaceVariant : null,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          slider,
        ],
      ),
    );
  }

  Widget _badged(BuildContext context, Widget icon, bool edited) => Badge(
    isLabelVisible: edited,
    smallSize: 7,
    alignment: AlignmentDirectional.bottomEnd,
    backgroundColor: Theme.of(context).colorScheme.secondary,
    child: icon,
  );

  /// Clears colour adjustments only (crop, text and drawings stay).
  Widget _resetAdjust() => Align(
    alignment: AlignmentDirectional.centerEnd,
    child: TextButton.icon(
      onPressed: c.doc.adjust.isEmpty ? null : () => c.set(c.doc.copyWith(adjust: const {})),
      icon: const Icon(Icons.restart_alt),
      label: const Text('Restablecer ajustes'),
    ),
  );

  List<Widget> _adjust() => simpleUi
      ? [
          // Filters first: one tap gives a look; sliders fine-tune it.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final e in filterPresets.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(e.key),
                      selected: mapEquals(c.doc.adjust, e.value),
                      onSelected: (_) => c.set(c.doc.copyWith(adjust: Map.of(e.value))),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final (key, label) in adjustments)
            if (_simpleAdjust.contains(key)) _slider(key, label),
          _resetAdjust(),
        ]
      : [
          for (final (key, label) in adjustments) _slider(key, label, min: key == 'sharpen' ? 0 : -1),
          _slider(vignetteKey, 'Viñeta'),
        ];

  List<Widget> _filters() => [
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final e in filterPresets.entries)
          ChoiceChip(
            label: Text(e.key),
            selected: mapEquals(c.doc.adjust, e.value),
            onSelected: (_) => c.set(c.doc.copyWith(adjust: Map.of(e.value))),
          ),
      ],
    ),
    const SizedBox(height: 12),
    const Text('Los filtros solo mueven los ajustes: puedes afinarlos después en Ajustes.'),
  ];

  List<Widget> _crop() {
    final src = c.srcSize;
    final aspects = <(String, double?)>[
      ('Libre', null),
      ('Original', src.width / src.height),
      ('1:1', 1),
      ('4:5', 4 / 5),
      ('3:2', 3 / 2),
      ('16:9', 16 / 9),
      ('9:16', 9 / 16),
    ];
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, a) in aspects)
            ChoiceChip(label: Text(label), selected: c.cropAspect == a, onSelected: (_) => c.setCropAspect(a)),
        ],
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 4,
        children: [
          IconButton.outlined(
            tooltip: 'Girar a la izquierda',
            icon: const Icon(Icons.rotate_left),
            onPressed: () => c.rotate(cw: false),
          ),
          IconButton.outlined(
            tooltip: 'Girar a la derecha',
            icon: const Icon(Icons.rotate_right),
            onPressed: () => c.rotate(cw: true),
          ),
          IconButton.outlined(
            tooltip: 'Voltear horizontal',
            icon: const Icon(Icons.flip),
            onPressed: () => c.flip(horizontal: true),
          ),
          IconButton.outlined(
            tooltip: 'Voltear vertical',
            icon: const RotatedBox(quarterTurns: 1, child: Icon(Icons.flip)),
            onPressed: () => c.flip(horizontal: false),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          const Expanded(child: Text('Enderezar')),
          Text('${c.doc.angle.toStringAsFixed(1)}°'),
        ],
      ),
      Slider(
        value: c.doc.angle,
        min: -45,
        max: 45,
        onChanged: (x) => c.set(c.doc.copyWith(angle: x), commit: false),
        onChangeEnd: (_) => c.commit(),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          TextButton.icon(
            onPressed: c.resetCrop,
            icon: const Icon(Icons.restart_alt),
            label: const Text('Restablecer'),
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: () => c.setTool(null),
            icon: const Icon(Icons.check),
            label: const Text('Listo'),
          ),
        ],
      ),
    ];
  }

  static const _regionKinds = {LayerKind.blur, LayerKind.pixelate};

  Widget _layerList(bool Function(Layer) show) {
    final layers = c.doc.layers.where(show).toList();
    if (layers.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (final l in layers)
          ListTile(
            dense: true,
            selected: l.id == c.selectedId,
            leading: Icon(switch (l.kind) {
              LayerKind.blur => Icons.blur_on,
              LayerKind.pixelate => Icons.grid_on,
              LayerKind.text => Icons.title,
              LayerKind.line => l.headEnd || l.headStart ? Icons.arrow_forward : Icons.horizontal_rule,
              LayerKind.rect => Icons.crop_square,
              LayerKind.ellipse => Icons.circle_outlined,
              LayerKind.polygon => Icons.hexagon_outlined,
              LayerKind.star => Icons.star_border,
              LayerKind.pen => Icons.gesture,
              LayerKind.step => Icons.looks_one_outlined,
              LayerKind.image => Icons.image_outlined,
            }),
            title: Text(switch (l.kind) {
              LayerKind.blur => 'Desenfoque',
              LayerKind.pixelate => 'Pixelado',
              LayerKind.text => l.text.split('\n').first,
              LayerKind.line => l.headEnd || l.headStart ? 'Flecha' : 'Línea',
              LayerKind.rect => 'Rectángulo',
              LayerKind.ellipse => 'Elipse',
              LayerKind.polygon => 'Polígono (${l.sides})',
              LayerKind.star => 'Estrella (${l.sides})',
              LayerKind.pen => l.opacity < 1 ? 'Resaltador' : 'Trazo',
              LayerKind.step => 'Paso ${l.number}',
              LayerKind.image => 'Imagen',
            }, overflow: TextOverflow.ellipsis),
            onTap: () => c.select(l.id),
          ),
      ],
    );
  }

  List<Widget> _retouch() {
    final l = c.selected;
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: () => c.addLayer(LayerKind.blur),
            icon: const Icon(Icons.blur_on),
            label: const Text('Desenfocar zona'),
          ),
          OutlinedButton.icon(
            onPressed: () => c.addLayer(LayerKind.pixelate),
            icon: const Icon(Icons.grid_on),
            label: const Text('Pixelar zona'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      const Text('Arrastra la zona para moverla y el punto de la esquina para cambiar su tamaño.'),
      const SizedBox(height: 8),
      _layerList((l) => _regionKinds.contains(l.kind)),
      if (l != null && _regionKinds.contains(l.kind)) ...[
        const Divider(),
        Text('Intensidad: ${(l.strength * 100).round()}'),
        Slider(
          value: l.strength,
          onChanged: (x) => c.updateLayer(l.copyWith(strength: x), commit: false),
          onChangeEnd: (_) => c.commit(),
        ),
        ..._arrange(),
      ],
    ];
  }

  static const _colors = [
    0xFFFFFFFF,
    0xFF000000,
    0xFFF4A6B8,
    0xFF2EC4B6,
    0xFFFFD60A,
    0xFFE63946,
    0xFF457B9D,
    0xFF2A9D8F,
  ];

  List<Widget> _text(BuildContext context) {
    final l = c.selected;
    final isText = l != null && l.kind == LayerKind.text;
    return [
      OutlinedButton.icon(
        onPressed: () => c.addLayer(LayerKind.text),
        icon: const Icon(Icons.add),
        label: const Text('Añadir texto'),
      ),
      const SizedBox(height: 8),
      _layerList((l) => l.kind == LayerKind.text),
      if (isText) ...[
        const Divider(),
        _TextField(key: ValueKey(l.id), layer: l, c: c),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final col in _colors)
              _swatch(context, col, l.color == col, () => c.updateLayer(l.copyWith(color: col))),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Contorno'),
          value: l.outline,
          onChanged: (v) => c.updateLayer(l.copyWith(outline: v)),
        ),
        ..._arrange(),
      ],
    ];
  }

  List<Widget> _image(BuildContext context) {
    final sel = c.selected;
    final img = sel != null && sel.kind == LayerKind.image ? sel : null;
    Future<void> pick() async {
      final files = await FilePicker.pickFiles(dialogTitle: 'Añadir imágenes', type: FileType.image);
      for (final f in files) {
        try {
          await c.addImageLayer(await f.readAsBytes());
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo abrir ${f.name}: $e')));
          }
        }
      }
    }

    final t = Theme.of(context).textTheme;
    return [
      StickerPicker(tile: simpleUi ? 56 : 50, onPick: (b) => c.addImageLayer(b, fraction: 0.3)),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: pick,
        icon: const Icon(Icons.add_photo_alternate_outlined),
        label: Text(simpleUi ? 'Añadir foto' : 'Añadir imagen…'),
      ),
      const SizedBox(height: 8),
      Text(
        'Arrastra, gira y cambia el tamaño en la foto. Los stickers se ven nítidos a cualquier tamaño.',
        style: t.bodySmall,
      ),
      const SizedBox(height: 8),
      _layerList((l) => l.kind == LayerKind.image),
      if (img != null) ...[
        const Divider(),
        Text('Opacidad: ${(img.opacity * 100).round()} %'),
        Slider(
          value: img.opacity,
          min: 0.05,
          onChanged: (v) => c.updateLayer(img.copyWith(opacity: v), commit: false),
          onChangeEnd: (_) => c.commit(),
        ),
        ..._arrange(),
      ],
    ];
  }

  List<Widget> _background(BuildContext context) {
    final cut = c.doc.cutout;
    final t = Theme.of(context).textTheme;
    if (c.segmenting) {
      return const [
        LinearProgressIndicator(),
        SizedBox(height: 12),
        Text('Separando a la persona u objeto del fondo… tarda unos segundos.'),
      ];
    }
    if (cut == null) {
      return [
        FilledButton.icon(
          onPressed: () => c.removeBackground().catchError((Object e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo quitar el fondo: $e')));
            }
          }),
          icon: const Icon(Icons.auto_fix_high),
          label: const Text('Quitar fondo'),
        ),
        const SizedBox(height: 12),
        const Text('Funciona sin conexión: la foto nunca sale de tu equipo.'),
      ];
    }
    Future<void> pickImage() async {
      final files = await FilePicker.pickFiles(dialogTitle: 'Imagen de fondo', type: FileType.image);
      if (files.isEmpty) return;
      try {
        await c.setBackgroundImage(await files.first.readAsBytes());
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo abrir la imagen: $e')));
        }
      }
    }

    return [
      Text('Fondo nuevo', style: t.titleSmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            label: const Text('Transparente'),
            selected: cut.bg == cutoutTransparent,
            onSelected: (_) => c.setCutoutBg(cutoutTransparent),
          ),
          ChoiceChip(
            label: const Text('Desenfocado'),
            selected: cut.bg == cutoutBlur,
            onSelected: (_) => c.setCutoutBg(cutoutBlur),
          ),
          ChoiceChip(
            avatar: const Icon(Icons.image_outlined, size: 18),
            label: const Text('Imagen…'),
            selected: cut.bg == cutoutImage,
            onSelected: (_) => pickImage(),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [for (final col in _colors) _swatch(context, col, cut.bg == col, () => c.setCutoutBg(col))],
      ),
      const Divider(height: 32),
      Text('Pincel de refinado', style: t.titleSmall),
      const SizedBox(height: 4),
      const Text('Pinta sobre la foto para corregir los bordes.'),
      const SizedBox(height: 8),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, icon: Icon(Icons.auto_fix_off), label: Text('Borrar')),
          ButtonSegment(value: true, icon: Icon(Icons.brush), label: Text('Restaurar')),
        ],
        selected: {c.brushKeep},
        onSelectionChanged: (v) => c.setBrush(keep: v.first),
      ),
      Row(
        children: [
          const Text('Tamaño'),
          Expanded(
            child: Slider(
              value: c.brushSize,
              min: 0.005,
              max: 0.15,
              onChanged: (v) => c.setBrush(size: v),
            ),
          ),
        ],
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: cut.strokes.isEmpty ? null : c.clearStrokes,
            icon: const Icon(Icons.layers_clear_outlined),
            label: const Text('Quitar retoques'),
          ),
          OutlinedButton.icon(
            onPressed: c.restoreBackground,
            icon: const Icon(Icons.undo),
            label: const Text('Volver al fondo original'),
          ),
        ],
      ),
    ];
  }

  Widget _swatch(BuildContext context, int col, bool selected, VoidCallback onTap, {String? tooltip}) => Tooltip(
    message: tooltip ?? '',
    child: InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: col == 0 ? null : Color(col),
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? Theme.of(context).colorScheme.primary : Colors.white24,
            width: selected ? 3 : 1,
          ),
        ),
        child: col == 0 ? const Icon(Icons.block, size: 16) : null,
      ),
    ),
  );

  /// Duplicate, stacking order, alignment and delete for the selected layer.
  List<Widget> _arrange() {
    if (simpleUi) {
      return [
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: c.deleteSelected,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Borrar'),
        ),
      ];
    }
    Widget btn(IconData icon, String tip, VoidCallback f) =>
        IconButton(tooltip: tip, visualDensity: VisualDensity.compact, icon: Icon(icon), onPressed: f);
    return [
      const SizedBox(height: 8),
      const Text('Organizar'),
      Wrap(
        children: [
          btn(Icons.copy_all_outlined, 'Duplicar (Ctrl+D)', c.duplicateSelected),
          btn(Icons.flip_to_front, 'Traer al frente', () => c.reorderSelected(1 << 20)),
          btn(Icons.arrow_upward, 'Subir', () => c.reorderSelected(1)),
          btn(Icons.arrow_downward, 'Bajar', () => c.reorderSelected(-1)),
          btn(Icons.flip_to_back, 'Enviar al fondo', () => c.reorderSelected(-(1 << 20))),
          btn(Icons.delete_outline, 'Eliminar (Supr)', c.deleteSelected),
        ],
      ),
      const Text('Alinear en la foto'),
      Wrap(
        children: [
          btn(Icons.align_horizontal_left, 'Izquierda', () => c.alignSelected(x: -1)),
          btn(Icons.align_horizontal_center, 'Centro horizontal', () => c.alignSelected(x: 0)),
          btn(Icons.align_horizontal_right, 'Derecha', () => c.alignSelected(x: 1)),
          btn(Icons.align_vertical_top, 'Arriba', () => c.alignSelected(y: -1)),
          btn(Icons.align_vertical_center, 'Centro vertical', () => c.alignSelected(y: 0)),
          btn(Icons.align_vertical_bottom, 'Abajo', () => c.alignSelected(y: 1)),
        ],
      ),
    ];
  }

  List<Widget> _draw(BuildContext context) {
    final sel = c.selected;
    final shape = sel != null && sel.isShape ? sel : null;
    final st = shape ?? c.drawStyle;
    return [
      Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          IconButton(
            tooltip: 'Seleccionar y mover',
            isSelected: c.drawPreset == null,
            icon: const Icon(Icons.near_me_outlined),
            onPressed: () => c.armDraw(null),
          ),
          for (var i = 0; i < drawPresets.length; i++)
            if (!simpleUi || _simpleDraw.contains(drawPresets[i].label))
              IconButton(
                tooltip: drawPresets[i].label,
                isSelected: c.drawPreset == i,
                icon: Icon(drawPresets[i].icon),
                onPressed: () => c.armDraw(i),
              ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        c.drawPreset == null
            ? 'Toca un dibujo para seleccionarlo: arrástralo, gíralo con el punto blanco y cambia su tamaño con el de la esquina.'
            : 'Arrastra sobre la foto para dibujar ${drawPresets[c.drawPreset!].label.toLowerCase()}.',
      ),
      const Divider(height: 24),
      Text(shape == null ? 'Estilo de los próximos dibujos' : 'Estilo del dibujo seleccionado'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final col in _colors)
            _swatch(context, col, st.color == col, () => c.setStyle((l) => l.copyWith(color: col))),
        ],
      ),
      if (!simpleUi) ...[
        const SizedBox(height: 12),
        const Text('Relleno'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _swatch(context, 0, st.fill == 0, () => c.setStyle((l) => l.copyWith(fill: 0)), tooltip: 'Sin relleno'),
            for (final col in _colors)
              _swatch(context, col, st.fill == col, () => c.setStyle((l) => l.copyWith(fill: col))),
          ],
        ),
      ],
      const SizedBox(height: 12),
      Text('Grosor: ${st.strokeWidth.round()} px'),
      Slider(
        value: st.strokeWidth.clamp(1, c.maxStroke),
        min: 1,
        max: c.maxStroke,
        onChanged: (v) => c.setStyle((l) => l.copyWith(strokeWidth: v.roundToDouble()), commit: false),
        onChangeEnd: (_) => c.commit(),
      ),
      if (!simpleUi) ...[
        Text('Opacidad: ${(st.opacity * 100).round()} %'),
        Slider(
          value: st.opacity,
          min: 0.1,
          onChanged: (v) => c.setStyle((l) => l.copyWith(opacity: v), commit: false),
          onChangeEnd: (_) => c.commit(),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Línea punteada'),
          value: st.dashed,
          onChanged: (v) => c.setStyle((l) => l.copyWith(dashed: v)),
        ),
        if (shape != null && shape.kind == LayerKind.line) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Punta al inicio'),
            value: shape.headStart,
            onChanged: (v) => c.updateLayer(shape.copyWith(headStart: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Punta al final'),
            value: shape.headEnd,
            onChanged: (v) => c.updateLayer(shape.copyWith(headEnd: v)),
          ),
        ],
        if (shape != null && (shape.kind == LayerKind.polygon || shape.kind == LayerKind.star)) ...[
          Text(shape.kind == LayerKind.star ? 'Puntas: ${shape.sides}' : 'Lados: ${shape.sides}'),
          Slider(
            value: shape.sides.toDouble(),
            min: 3,
            max: 12,
            divisions: 9,
            onChanged: (v) => c.updateLayer(shape.copyWith(sides: v.round()), commit: false),
            onChangeEnd: (_) => c.commit(),
          ),
        ],
      ],
      if (shape != null && shape.kind == LayerKind.step)
        Row(
          children: [
            const Expanded(child: Text('Número')),
            IconButton(
              icon: const Icon(Icons.remove),
              onPressed: shape.number > 1 ? () => c.updateLayer(shape.copyWith(number: shape.number - 1)) : null,
            ),
            Text('${shape.number}'),
            IconButton(
              icon: const Icon(Icons.add),
              onPressed: () => c.updateLayer(shape.copyWith(number: shape.number + 1)),
            ),
          ],
        ),
      if (shape != null) ..._arrange(),
      if (!simpleUi) ...[const Divider(height: 24), _layerList((l) => l.isShape)],
    ];
  }
}

/// Keeps its own controller so typing doesn't reset the cursor on every rebuild.
class _TextField extends StatefulWidget {
  const _TextField({super.key, required this.layer, required this.c});
  final Layer layer;
  final EditorController c;

  @override
  State<_TextField> createState() => _TextFieldState();
}

class _TextFieldState extends State<_TextField> {
  late final _ctl = TextEditingController(text: widget.layer.text);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _ctl,
    minLines: 1,
    maxLines: 4,
    decoration: const InputDecoration(labelText: 'Texto', border: OutlineInputBorder()),
    // Each keystroke is a preview; leaving the field records one undo step.
    onChanged: (t) {
      final l = widget.c.selected;
      if (l != null) widget.c.updateLayer(l.copyWith(text: t), commit: false);
    },
    onTapOutside: (_) {
      widget.c.commit();
      FocusScope.of(context).unfocus();
    },
    onEditingComplete: widget.c.commit,
  );
}

class _SizeForm extends StatefulWidget {
  const _SizeForm({super.key, required this.c});
  final EditorController c;

  @override
  State<_SizeForm> createState() => _SizeFormState();
}

class _SizeFormState extends State<_SizeForm> {
  final _w = TextEditingController(), _h = TextEditingController();
  bool _lock = true;

  EditorController get c => widget.c;
  Size get _base => c.doc.frameSize(c.srcSize); // crop, or the letterbox around it

  @override
  void initState() {
    super.initState();
    _sync();
  }

  void _sync() {
    final s = c.doc.outSize(c.srcSize);
    _w.text = s.width.round().toString();
    _h.text = s.height.round().toString();
  }

  @override
  void dispose() {
    _w.dispose();
    _h.dispose();
    super.dispose();
  }

  void _apply(Size s) {
    final base = _base;
    final same = (s.width - base.width).abs() < 0.5 && (s.height - base.height).abs() < 0.5;
    c.set(c.doc.copyWith(outputSize: same ? null : s));
    setState(_sync);
  }

  void _edited({required bool width}) {
    final w = double.tryParse(_w.text), h = double.tryParse(_h.text);
    if (w == null || h == null || w < 1 || h < 1 || w > 30000 || h > 30000) return;
    final base = _base;
    if (!_lock) return _apply(Size(w, h));
    _apply(
      width
          ? Size(w, (w * base.height / base.width).roundToDouble())
          : Size((h * base.width / base.height).roundToDouble(), h),
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = _base;
    Widget field(TextEditingController t, String label, {required bool width}) => Expanded(
      child: TextField(
        controller: t,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label, suffixText: 'px', border: const OutlineInputBorder()),
        onSubmitted: (_) => _edited(width: width),
        onTapOutside: (_) => _edited(width: width),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Lienzo sin escalar: ${base.width.round()} × ${base.height.round()} px'),
        const SizedBox(height: 12),
        Row(
          children: [
            field(_w, 'Ancho', width: true),
            IconButton(
              tooltip: _lock ? 'Proporción bloqueada' : 'Proporción libre',
              icon: Icon(_lock ? Icons.link : Icons.link_off),
              onPressed: () => setState(() => _lock = !_lock),
            ),
            field(_h, 'Alto', width: false),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final pct in [25, 50, 75, 100])
              ActionChip(
                label: Text('$pct %'),
                onPressed: () =>
                    _apply(Size((base.width * pct / 100).roundToDouble(), (base.height * pct / 100).roundToDouble())),
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('El tamaño se aplica al guardar; la vista previa muestra el recorte.'),
      ],
    );
  }
}

/// Social-network sizes and the user's own presets. Crop to the shape, or keep everything and fill.
class _PresetPicker extends StatefulWidget {
  const _PresetPicker({required this.c});
  final EditorController c;

  @override
  State<_PresetPicker> createState() => _PresetPickerState();
}

class _PresetPickerState extends State<_PresetPicker> {
  final _store = CustomPresets();
  List<SizePreset> _custom = [];
  bool _fill = false;
  int _frameColor = 0; // 0 = blur

  EditorController get c => widget.c;

  @override
  void initState() {
    super.initState();
    _fill = c.doc.frameAspect != null;
    _frameColor = c.doc.frameColor;
    _store.load().then((v) => mounted ? setState(() => _custom = v) : null);
  }

  bool _active(SizePreset p) {
    final o = c.doc.outputSize;
    return o != null && o.width == p.width && o.height == p.height;
  }

  void _apply(SizePreset p) => c.applyPreset(p, fill: _fill, frameColor: _frameColor);

  Future<void> _saveCurrent() async {
    final size = c.doc.outSize(c.srcSize);
    final name = TextEditingController(text: 'Mi tamaño');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Guardar ${size.width.round()}×${size.height.round()} px'),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nombre'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    final n = name.text.trim();
    name.dispose();
    if (ok != true || n.isEmpty) return;
    final list = [..._custom, SizePreset(n, size.width.round(), size.height.round())];
    await _store.save(list);
    setState(() => _custom = list);
  }

  Future<void> _delete(SizePreset p) async {
    final list = _custom.where((x) => x != p).toList();
    await _store.save(list);
    setState(() => _custom = list);
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    Widget chip(SizePreset p, {VoidCallback? onDeleted}) => InputChip(
      label: Text(p.label),
      selected: _active(p),
      onPressed: () => _apply(p),
      onDeleted: onDeleted,
      deleteButtonTooltipMessage: 'Borrar preset',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Redes sociales y portadas', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, icon: Icon(Icons.crop), label: Text('Recortar')),
            ButtonSegment(value: true, icon: Icon(Icons.fit_screen), label: Text('Rellenar')),
          ],
          selected: {_fill},
          onSelectionChanged: (v) => setState(() => _fill = v.first),
        ),
        const SizedBox(height: 6),
        Text(
          _fill
              ? 'Se conserva toda la foto y el espacio sobrante se rellena.'
              : 'La foto se recorta a la forma del formato (ajústalo en Recortar).',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (_fill) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final col in [0, ...EditPanel._colors])
                Tooltip(
                  message: col == 0 ? 'Foto desenfocada' : '',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      setState(() => _frameColor = col);
                      if (c.doc.frameAspect != null) c.set(c.doc.copyWith(frameColor: col));
                    },
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: col == 0 ? null : Color(col),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _frameColor == col ? primary : Colors.white24,
                          width: _frameColor == col ? 3 : 1,
                        ),
                      ),
                      child: col == 0 ? const Icon(Icons.blur_on, size: 18) : null,
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final p in socialPresets) chip(p)]),
        const SizedBox(height: 12),
        Text('Mis tamaños', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in _custom) chip(p, onDeleted: () => _delete(p)),
            ActionChip(
              avatar: const Icon(Icons.add),
              label: const Text('Guardar tamaño actual'),
              onPressed: _saveCurrent,
            ),
          ],
        ),
        if (c.doc.outputSize != null || c.doc.frameAspect != null) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: c.clearPreset,
            icon: const Icon(Icons.restart_alt),
            label: const Text('Quitar tamaño y relleno'),
          ),
        ],
      ],
    );
  }
}
