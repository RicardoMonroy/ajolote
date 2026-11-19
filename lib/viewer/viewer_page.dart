import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../editor/batch_dialog.dart';
import '../editor/composition_dialog.dart';
import '../editor/edit_panel.dart';
import '../editor/export_dialog.dart';
import '../editor/editor_controller.dart';
import '../editor/overlays.dart';
import '../editor/render.dart';
import '../editor/ui_mode.dart';
import '../model/edit.dart';
import '../model/photo.dart';
import '../model/project.dart';
import '../src/rust/api/imaging.dart' as rs;

/// Keep in sync with `version:` in pubspec.yaml.
const appVersion = '0.1.0';

/// Decoded photo ready to show, edit and save.
class LoadedPhoto {
  LoadedPhoto(this.image, this.bytes, this.originalName, this.info, this.fileSize);
  final ui.Image image;
  final Uint8List bytes; // encoded original, kept for `.ajolote` projects
  final String originalName;
  final rs.ImageInfo info;
  final int fileSize;
}

bool get _typing => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

Future<ui.Image> _toUiImage(rs.DecodedImage d) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(d.rgba, d.width, d.height, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

class ViewerPage extends StatefulWidget {
  const ViewerPage({
    super.key,
    this.openPath,
    this.photos,
    this.startTool,
    this.active = true,
    this.onStatus,
    this.onOpenElsewhere,
  });

  /// Opens this file with its folder siblings.
  final String? openPath;

  /// Or opens exactly these photos.
  final List<Photo>? photos;

  /// Opens the editor on this tool once the first photo loads (new compositions).
  final EditTool? startTool;

  /// Only the visible tab handles keys.
  final bool active;

  /// Reports the title, whether there are unsaved edits and whether toolbars show (for the tab strip).
  final void Function(String title, bool dirty, bool chrome)? onStatus;

  /// Called instead of replacing the photos when this viewer has unsaved edits.
  final void Function(List<Photo> photos, String? path, EditTool? tool)? onOpenElsewhere;

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  final _tc = TransformationController();
  final _strip = ScrollController();
  final _thumbs = <Photo, Future<Uint8List>>{};
  final _histories = <Photo, History>{};

  List<Photo> _photos = [];
  int _index = 0;
  LoadedPhoto? _loaded;
  EditorController? _ed;
  bool _editing = false;
  bool _loading = false;
  bool _original = false; // held: show the photo without colour edits, drawings or cutout
  late EditTool? _pendingTool = widget.startTool;
  bool _fitMode = true;
  bool _showInfo = false;
  bool _chrome = true; // toolbars visible
  Size _viewport = Size.zero;
  int _loadToken = 0;

  static const _thumbExtent = 76.0;

  @override
  void initState() {
    super.initState();
    _tc.addListener(() => setState(() {}));
    HardwareKeyboard.instance.addHandler(_onKey);
    final path = widget.openPath;
    if (path != null) _setPhotos(folderPhotos(path), path: path);
    if (widget.photos case final ph?) _setPhotos(ph);
  }

  /// Any photo of this viewer has unsaved edits.
  bool get dirty => _histories.values.any((h) => h.dirty);

  (String, bool, bool)? _reported;

  void _reportStatus() {
    final status = (_photos.isEmpty ? 'Nueva pestaña' : _photos[_index].name, dirty, _chrome);
    if (status == _reported || widget.onStatus == null) return;
    _reported = status;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onStatus!(status.$1, status.$2, status.$3);
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _ed?.dispose();
    _tc.dispose();
    _strip.dispose();
    super.dispose();
  }

  // ---------- loading ----------

  bool get _isDesktop => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  /// Batch and composition: desktop UI only (phase 7 keeps Android simple).
  bool get _fullUi => _isDesktop && !simpleUi;

  Future<void> _open() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Abrir imágenes',
      type: FileType.custom,
      allowedExtensions: openableExtensions,
    );
    if (files.isEmpty) return;
    final first = files.first.path;
    final (photos, path) = files.length == 1 && _isDesktop && first != null
        ? (folderPhotos(first), first)
        : ([for (final f in files) Photo(name: f.name, path: f.path, read: f.readAsBytes)], null);
    await _openPhotos(photos, path);
  }

  bool _dragging = false;

  /// Files dropped on the window: open them (one file brings its folder), or with the Imagen
  /// tool open, add them as picture layers. A dropped folder opens its images.
  Future<void> _onDrop(DropDoneDetails d) async {
    setState(() => _dragging = false);
    final paths = <String>[
      for (final f in d.files)
        if (FileSystemEntity.isDirectorySync(f.path))
          ...folderPhotos(p.join(f.path, '_')).map((ph) => ph.path!)
        else if (isOpenablePath(f.path))
          f.path,
    ];
    if (paths.isEmpty) return _toast('No hay imágenes compatibles en lo que soltaste.');
    final ed = _ed;
    if (_editing && ed != null && ed.tool == EditTool.image) {
      for (final path in paths.where((x) => !isProjectName(x))) {
        await ed.addImageLayer(await File(path).readAsBytes());
      }
      return;
    }
    final (photos, path) = paths.length == 1
        ? (folderPhotos(paths.first), paths.first)
        : (paths.map(Photo.file).toList(), null);
    await _openPhotos(photos, path);
  }

  Future<void> _openPhotos(List<Photo> photos, String? path) async {
    // Never drop unsaved work: open somewhere else (a new tab) instead.
    if (dirty && widget.onOpenElsewhere != null) return widget.onOpenElsewhere!(photos, path, null);
    if (dirty && !await _confirmDiscard()) return;
    _setPhotos(photos, path: path);
  }

  void _setPhotos(List<Photo> photos, {String? path}) {
    if (photos.isEmpty) return;
    _thumbs.clear();
    _histories.clear();
    _photos = photos;
    final i = path == null ? 0 : photos.indexWhere((ph) => ph.path == path);
    _show(i < 0 ? 0 : i);
  }

  Future<void> _show(int index) async {
    if (index < 0 || index >= _photos.length) return;
    final token = ++_loadToken;
    setState(() {
      _index = index;
      _loading = true;
    });
    _scrollStripTo(index);
    try {
      final photo = _photos[index];
      final raw = await photo.read();
      var (bytes, name, doc) = (raw, photo.name, const EditDoc());
      (Matte?, Uint8List?) cutout = (null, null);
      Map<String, Uint8List> images = const {};
      if (isProjectName(photo.name)) {
        final pr = decodeProject(raw);
        (bytes, name, doc) = (pr.$1, pr.$2, pr.$3);
        cutout = (pr.$4, pr.$5);
        images = pr.$6;
      }
      final results = await Future.wait([rs.decodeImage(bytes: bytes), rs.imageInfo(bytes: bytes)]);
      final image = await _toUiImage(results[0] as rs.DecodedImage);
      if (token != _loadToken) return image.dispose(); // user moved on
      final tool = _ed?.tool;
      _ed?.dispose();
      _loaded?.image.dispose();
      setState(() {
        _loaded = LoadedPhoto(image, bytes, name, results[1] as rs.ImageInfo, raw.length);
        final history = _histories.putIfAbsent(
          photo,
          () => History(doc)
            ..matte = cutout.$1
            ..background = cutout.$2
            ..images.addAll(images),
        );
        _ed = EditorController(image, history)
          ..tool = tool
          ..addListener(_onEdit);
        _loading = false;
        if (_pendingTool case final t?) {
          _editing = true;
          _ed!.setTool(t);
          _pendingTool = null;
        }
      });
      _fit();
    } catch (e) {
      if (token != _loadToken) return;
      setState(() => _loading = false);
      _toast('No se pudo abrir ${_photos[index].name}: $e');
    }
  }

  Size _lastCanvas = Size.zero;

  void _onEdit() {
    setState(() {});
    final size = _ed!.canvasSize;
    if (size != _lastCanvas) {
      _lastCanvas = size;
      _fit(); // cropping/rotating changed what is on screen
    }
  }

  /// Esc: leave clean screen, else stop drawing, else deselect.
  void _escape() {
    final ed = _ed;
    if (!_chrome) return _toggleChrome();
    if (ed == null) return;
    ed.drawPreset != null ? ed.armDraw(null) : ed.select(null);
  }

  void _toggleEditing() {
    if (_ed == null) return;
    setState(() => _editing = !_editing);
    _ed!.setTool(_editing ? (_ed!.tool ?? EditTool.adjust) : null);
  }

  /// Asks before dropping unsaved edits (Android has a single viewer, no tabs).
  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Descartar cambios?'),
          content: const Text('Hay ediciones sin guardar. Se perderán.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Descartar')),
          ],
        ),
      ) ??
      false;

  /// Android back: leave the editor first, then ask before closing with unsaved edits.
  Future<void> _back() async {
    if (_editing) return _toggleEditing();
    if (!_chrome) return _toggleChrome();
    if (await _confirmDiscard()) SystemNavigator.pop();
  }

  void _about() => showAboutDialog(
    context: context,
    applicationName: 'Ajolote',
    applicationVersion: appVersion,
    applicationIcon: Image.asset('assets/brand/icon_256.png', width: 64, height: 64),
    applicationLegalese: '© 2026 Ricardo Monroy · Licencia MIT',
    children: const [
      SizedBox(height: 16),
      Text('Edita, transforma, regenera.'),
      SizedBox(height: 12),
      Text(
        'Editor de fotos libre y sin conexión: tus fotos nunca salen de tu equipo. '
        'Quitar fondo usa BiRefNet (MIT) sobre ONNX Runtime (MIT).',
      ),
    ],
  );

  void _toast(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  // ---------- zoom ----------

  // X-axis scale; getMaxScaleOnAxis() would include Z (always 1) and never report < 100%.
  double get _scale => _tc.value.storage[0];

  void _setScaleCentered(double scale) {
    final size = _ed?.canvasSize;
    if (size == null || _viewport.isEmpty) return;
    final dx = (_viewport.width - size.width * scale) / 2;
    final dy = (_viewport.height - size.height * scale) / 2;
    _tc.value = Matrix4.translationValues(dx, dy, 0)..multiply(Matrix4.diagonal3Values(scale, scale, 1));
  }

  void _fit() {
    final size = _ed?.canvasSize;
    if (size == null || _viewport.isEmpty) return;
    _fitMode = true;
    _lastCanvas = size;
    // Leave room around the canvas while editing so crop handles stay reachable.
    final m = _editing ? 48.0 : 0.0;
    _setScaleCentered(fitScale(_viewport.width - m, _viewport.height - m, size.width, size.height));
  }

  void _actualSize() {
    _fitMode = false;
    _setScaleCentered(1);
  }

  /// Zoom by [factor] keeping the viewport centre fixed.
  void _zoomBy(double factor) {
    if (_loaded == null) return;
    _fitMode = false;
    final c = _viewport.center(Offset.zero);
    final scene = _tc.toScene(c);
    final s = (_scale * factor).clamp(0.01, 32.0);
    _tc.value = Matrix4.translationValues(c.dx - scene.dx * s, c.dy - scene.dy * s, 0)
      ..multiply(Matrix4.diagonal3Values(s, s, 1));
  }

  void _toggleChrome() {
    setState(() => _chrome = !_chrome);
    if (Platform.isAndroid) {
      SystemChrome.setEnabledSystemUIMode(_chrome ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
    }
  }

  void _scrollStripTo(int index) {
    if (!_strip.hasClients) return;
    final target = index * _thumbExtent - (_strip.position.viewportDimension - _thumbExtent) / 2;
    _strip.animateTo(
      target.clamp(0, _strip.position.maxScrollExtent),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  // ---------- save ----------

  Future<void> _saveAs() async {
    final loaded = _loaded, ed = _ed;
    if (loaded == null || ed == null) return;
    ed.commit();
    var ext = p.extension(loaded.originalName).replaceFirst('.', '').toLowerCase();
    if (ed.doc.cutout?.bg == cutoutTransparent && !alphaFormats.contains(ext)) ext = 'png';
    final result = await showDialog<ExportResult>(
      context: context,
      builder: (_) => ExportDialog(
        original: loaded.image,
        doc: ed.doc,
        matte: ed.matte,
        background: ed.background,
        images: ed.images,
        originalSize: loaded.fileSize,
        initialFormat: ext == 'jpeg' ? 'jpg' : ext,
      ),
    );
    if (result == null) return;
    final format = result.format;
    try {
      final cut = ed.doc.cutout;
      final bytes =
          result.bytes ??
          encodeProject(
            loaded.bytes,
            loaded.originalName,
            ed.doc,
            matte: cut == null ? null : ed.history.matte,
            background: cut?.bg == cutoutImage ? ed.history.background : null,
            images: ed.history.images,
          );
      final name = '${p.basenameWithoutExtension(_photos[_index].name)}.$format';
      final mime = exportMime[format] ?? 'application/octet-stream';
      if (result.share) {
        // Sharing is not saving: the unsaved-edits marker stays.
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(bytes, mimeType: mime, name: name)],
            fileNameOverrides: [name],
          ),
        );
        return;
      }
      final uri = await FilePicker.saveFile(dialogTitle: 'Guardar como', fileName: name, bytes: bytes, mimeType: mime);
      if (uri != null) {
        ed.history.saved = ed.doc;
        setState(() {});
        _toast('Guardado: ${uri.scheme == 'file' ? uri.toFilePath() : name} (${formatBytes(bytes.length)})');
      }
    } catch (e) {
      _toast('No se pudo guardar: $e');
    }
  }

  Future<void> _newComposition() async {
    final canvas = await showDialog<Photo>(context: context, builder: (_) => const CompositionDialog());
    if (canvas == null || !mounted) return;
    // Keep this tab's photos: a composition gets its own tab when tabs exist.
    if (_photos.isNotEmpty && widget.onOpenElsewhere != null) {
      return widget.onOpenElsewhere!([canvas], null, EditTool.image);
    }
    _pendingTool = EditTool.image;
    _setPhotos([canvas]);
  }

  Future<void> _batch() async {
    final ed = _ed;
    if (ed == null || !_fullUi || _photos.length < 2) return;
    ed.commit();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BatchDialog(
        photos: _photos,
        current: _photos[_index],
        doc: ed.doc,
        srcSize: ed.srcSize,
        backgroundBytes: ed.history.background,
        images: ed.images,
      ),
    );
  }

  // ---------- UI ----------

  Map<ShortcutActivator, VoidCallback> get _shortcuts => {
    const SingleActivator(LogicalKeyboardKey.keyO, control: true): _open,
    const SingleActivator(LogicalKeyboardKey.keyS, control: true): _saveAs,
    const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () => _ed?.undo(),
    const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): () => _ed?.redo(),
    const SingleActivator(LogicalKeyboardKey.keyY, control: true): () => _ed?.redo(),
    const SingleActivator(LogicalKeyboardKey.keyD, control: true): () => _ed?.duplicateSelected(),
    const SingleActivator(LogicalKeyboardKey.keyB, control: true): _batch,
    const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
      if (_fullUi) _newComposition();
    },
    // Plain keys are ignored while typing in a text field.
    for (final (key, action) in <(LogicalKeyboardKey, VoidCallback)>[
      (LogicalKeyboardKey.arrowRight, () => _show(_index + 1)),
      (LogicalKeyboardKey.arrowLeft, () => _show(_index - 1)),
      (LogicalKeyboardKey.digit0, _fit),
      (LogicalKeyboardKey.digit1, _actualSize),
      (LogicalKeyboardKey.equal, () => _zoomBy(1.25)),
      (LogicalKeyboardKey.numpadAdd, () => _zoomBy(1.25)),
      (LogicalKeyboardKey.minus, () => _zoomBy(0.8)),
      (LogicalKeyboardKey.numpadSubtract, () => _zoomBy(0.8)),
      (LogicalKeyboardKey.keyF, _toggleChrome),
      (LogicalKeyboardKey.f11, _toggleChrome),
      (LogicalKeyboardKey.keyE, _toggleEditing),
      (LogicalKeyboardKey.delete, () => _ed?.deleteSelected()),
      (LogicalKeyboardKey.escape, _escape),
      (LogicalKeyboardKey.keyI, () => setState(() => _showInfo = !_showInfo)),
    ])
      SingleActivator(key): () {
        if (!_typing) action();
      },
  };

  /// Global handler: works wherever focus is (focus can fall back to the root scope).
  void _setOriginal(bool v) {
    if (_original != v && _ed != null) setState(() => _original = v);
  }

  bool _onKey(KeyEvent e) {
    // Hold \ to see the original (Lightroom's key); needs key-up too.
    if (e.logicalKey == LogicalKeyboardKey.backslash && widget.active && !_typing) {
      _setOriginal(e is! KeyUpEvent);
      return true;
    }
    if (!widget.active || e is KeyUpEvent || _typing || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    for (final MapEntry(key: activator, value: action) in _shortcuts.entries) {
      if (activator.accepts(e, HardwareKeyboard.instance)) {
        action();
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    _reportStatus();
    final hasPhoto = _loaded != null;
    final narrow = MediaQuery.sizeOf(context).width < 700;
    return PopScope(
      canPop: !_editing && _chrome && !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: _chrome ? (simpleUi ? _toolbar(hasPhoto, narrow) : _desktopToolbar(hasPhoto, narrow)) : null,
        body: DropTarget(
          enable: _isDesktop && widget.active,
          onDragEntered: (_) => setState(() => _dragging = true),
          onDragExited: (_) => setState(() => _dragging = false),
          onDragDone: _onDrop,
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: Flex(
                      direction: narrow ? Axis.vertical : Axis.horizontal,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(child: hasPhoto ? _viewer() : _empty()),
                              if (_showInfo && hasPhoto && _chrome)
                                _card(
                                  SizedBox(
                                    width: narrow ? 240 : 300,
                                    child: _InfoPanel(photo: _photos[_index], loaded: _loaded!),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_editing && hasPhoto && _chrome)
                          _card(
                            SizedBox(
                              width: narrow ? null : (simpleUi ? 340 : 380),
                              height: narrow ? (simpleUi ? 340 : 300) : null,
                              child: EditPanel(c: _ed!),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Phones: the strip would squeeze the photo while editing.
                  if (_chrome && _photos.length > 1 && !(simpleUi && _editing)) _thumbStrip(),
                ],
              ),
              if (_dragging) Positioned.fill(child: _dropHint()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dropHint() {
    final scheme = Theme.of(context).colorScheme;
    final asLayer = _editing && _ed?.tool == EditTool.image;
    return IgnorePointer(
      child: Container(
        margin: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: scheme.primary, width: 3),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                asLayer ? Icons.add_photo_alternate_outlined : Icons.file_download_outlined,
                size: 64,
                color: scheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                asLayer ? 'Suelta para añadir como imagen' : 'Suelta para abrir',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Desktop: side panels float as rounded cards over the dark workspace; Android keeps them edge to edge.
  Widget _card(Widget child) => simpleUi
      ? child
      : Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: child,
          ),
        );

  /// A pill holding related toolbar buttons.
  Widget _group(List<Widget> children) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 4),
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
    ),
    child: IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          visualDensity: VisualDensity.compact,
          iconSize: 20,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );

  /// Desktop toolbar: file name and position on the left; grouped actions; Editar and Guardar labelled.
  PreferredSizeWidget _desktopToolbar(bool hasPhoto, bool narrow) {
    final ed = _ed;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final dirty = ed != null && ed.history.dirty;
    final labelled = !narrow;
    Widget labelButton({
      required String tooltip,
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
      bool primary = false,
      bool selected = false,
    }) {
      final Widget b = !labelled
          ? (primary
                ? IconButton.filled(icon: Icon(icon), onPressed: onPressed)
                : IconButton(isSelected: selected, icon: Icon(icon), onPressed: onPressed))
          : primary
          ? FilledButton.icon(onPressed: onPressed, icon: Icon(icon, size: 18), label: Text(label))
          : selected
          ? FilledButton.tonalIcon(onPressed: onPressed, icon: Icon(icon, size: 18), label: Text(label))
          : OutlinedButton.icon(onPressed: onPressed, icon: Icon(icon, size: 18), label: Text(label));
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Tooltip(message: tooltip, child: b),
      );
    }

    return AppBar(
      toolbarHeight: 60,
      shape: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4))),
      title: _photos.isEmpty
          ? const Text('Ajolote')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_photos[_index].name}${dirty ? ' •' : ''}',
                  overflow: TextOverflow.ellipsis,
                  style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  [
                    if (_photos.length > 1) '${_index + 1} de ${_photos.length}',
                    if (_loaded case final l?) '${l.info.width} × ${l.info.height}',
                    if (dirty) 'sin guardar',
                  ].join('  ·  '),
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
      actions: [
        _group([
          IconButton(
            tooltip: 'Deshacer (Ctrl+Z)',
            icon: const Icon(Icons.undo),
            onPressed: ed != null && ed.history.canUndo ? ed.undo : null,
          ),
          IconButton(
            tooltip: 'Rehacer (Ctrl+Shift+Z)',
            icon: const Icon(Icons.redo),
            onPressed: ed != null && ed.history.canRedo ? ed.redo : null,
          ),
          if (dirty)
            Listener(
              onPointerDown: (_) => _setOriginal(true),
              onPointerUp: (_) => _setOriginal(false),
              onPointerCancel: (_) => _setOriginal(false),
              child: IconButton(
                tooltip: 'Mantén presionado para ver el original (\\)',
                isSelected: _original,
                icon: const Icon(Icons.compare),
                onPressed: () {},
              ),
            ),
        ]),
        _group([
          IconButton(tooltip: 'Abrir (Ctrl+O)', icon: const Icon(Icons.folder_open_outlined), onPressed: _open),
          IconButton(
            tooltip: 'Nueva composición (Ctrl+N)',
            icon: const Icon(Icons.dashboard_customize_outlined),
            onPressed: _newComposition,
          ),
          if (_photos.length > 1)
            IconButton(
              tooltip: 'Procesar en lote (Ctrl+B)',
              icon: const Icon(Icons.dynamic_feed_outlined),
              onPressed: hasPhoto ? _batch : null,
            ),
        ]),
        _group([
          IconButton(
            tooltip: 'Información (I)',
            isSelected: _showInfo,
            icon: const Icon(Icons.info_outline),
            onPressed: hasPhoto ? () => setState(() => _showInfo = !_showInfo) : null,
          ),
          IconButton(
            tooltip: 'Pantalla limpia (F)',
            icon: const Icon(Icons.fullscreen),
            onPressed: hasPhoto ? _toggleChrome : null,
          ),
          IconButton(tooltip: 'Acerca de Ajolote', icon: const Icon(Icons.help_outline), onPressed: _about),
        ]),
        const SizedBox(width: 8),
        labelButton(
          tooltip: 'Editar (E)',
          icon: _editing ? Icons.edit : Icons.edit_outlined,
          label: 'Editar',
          selected: _editing,
          onPressed: hasPhoto ? _toggleEditing : null,
        ),
        labelButton(
          tooltip: 'Guardar como (Ctrl+S)',
          icon: Icons.save_alt,
          label: 'Guardar',
          primary: true,
          onPressed: hasPhoto ? _saveAs : null,
        ),
        const SizedBox(width: 12),
      ],
    );
  }

  /// Desktop: zoom controls float over the bottom of the photo.
  Widget _zoomPill() => Positioned(
    bottom: 12,
    left: 0,
    right: 0,
    child: Center(
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh.withValues(alpha: 0.92),
        elevation: 3,
        shape: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: IconButtonTheme(
            data: IconButtonThemeData(style: IconButton.styleFrom(visualDensity: VisualDensity.compact, iconSize: 18)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(tooltip: 'Alejar (−)', icon: const Icon(Icons.remove), onPressed: () => _zoomBy(0.8)),
                SizedBox(
                  width: 52,
                  child: Text(
                    '${(_scale * 100).round()}%',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                ),
                IconButton(tooltip: 'Acercar (+)', icon: const Icon(Icons.add), onPressed: () => _zoomBy(1.25)),
                const SizedBox(height: 20, child: VerticalDivider(width: 12)),
                IconButton(tooltip: 'Ajustar (0)', icon: const Icon(Icons.fit_screen_outlined), onPressed: _fit),
                IconButton(tooltip: 'Tamaño real (1)', icon: const Icon(Icons.crop_original), onPressed: _actualSize),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  PreferredSizeWidget _toolbar(bool hasPhoto, bool narrow) {
    final ed = _ed;
    final edited = ed != null && ed.history.dirty ? ' •' : '';
    final title = _photos.isEmpty ? 'Ajolote' : '${_photos[_index].name}$edited  ·  ${_index + 1}/${_photos.length}';
    return AppBar(
      title: Text(title, overflow: TextOverflow.ellipsis),
      actions: [
        IconButton(
          tooltip: 'Deshacer (Ctrl+Z)',
          icon: const Icon(Icons.undo),
          onPressed: ed != null && ed.history.canUndo ? ed.undo : null,
        ),
        IconButton(
          tooltip: 'Rehacer (Ctrl+Shift+Z)',
          icon: const Icon(Icons.redo),
          onPressed: ed != null && ed.history.canRedo ? ed.redo : null,
        ),
        if (ed != null && ed.history.dirty)
          Listener(
            onPointerDown: (_) => _setOriginal(true),
            onPointerUp: (_) => _setOriginal(false),
            onPointerCancel: (_) => _setOriginal(false),
            child: IconButton(
              tooltip: 'Mantén presionado para ver el original (\\)',
              isSelected: _original,
              icon: const Icon(Icons.compare),
              onPressed: () {},
            ),
          ),
        IconButton(
          tooltip: 'Editar (E)',
          isSelected: _editing,
          icon: const Icon(Icons.edit_outlined),
          selectedIcon: const Icon(Icons.edit),
          onPressed: hasPhoto ? _toggleEditing : null,
        ),
        if (_fullUi && _photos.length > 1)
          IconButton(
            tooltip: 'Procesar en lote (Ctrl+B)',
            icon: const Icon(Icons.dynamic_feed_outlined),
            onPressed: hasPhoto ? _batch : null,
          ),
        const VerticalDivider(indent: 12, endIndent: 12),
        IconButton(tooltip: 'Abrir (Ctrl+O)', icon: const Icon(Icons.folder_open), onPressed: _open),
        if (_fullUi)
          IconButton(
            tooltip: 'Nueva composición (Ctrl+N)',
            icon: const Icon(Icons.dashboard_customize_outlined),
            onPressed: _newComposition,
          ),
        IconButton(
          tooltip: 'Guardar como (Ctrl+S)',
          icon: const Icon(Icons.save_alt),
          onPressed: hasPhoto ? _saveAs : null,
        ),
        if (!narrow) ...[
          const VerticalDivider(indent: 12, endIndent: 12),
          IconButton(
            tooltip: 'Alejar (−)',
            icon: const Icon(Icons.zoom_out),
            onPressed: hasPhoto ? () => _zoomBy(0.8) : null,
          ),
          SizedBox(width: 56, child: Text(hasPhoto ? '${(_scale * 100).round()}%' : '', textAlign: TextAlign.center)),
          IconButton(
            tooltip: 'Acercar (+)',
            icon: const Icon(Icons.zoom_in),
            onPressed: hasPhoto ? () => _zoomBy(1.25) : null,
          ),
          IconButton(tooltip: 'Ajustar (0)', icon: const Icon(Icons.fit_screen), onPressed: hasPhoto ? _fit : null),
          IconButton(
            tooltip: 'Tamaño real (1)',
            icon: const Icon(Icons.crop_original),
            onPressed: hasPhoto ? _actualSize : null,
          ),
        ],
        if (!simpleUi)
          IconButton(
            tooltip: 'Información (I)',
            isSelected: _showInfo,
            icon: const Icon(Icons.info_outline),
            onPressed: hasPhoto ? () => setState(() => _showInfo = !_showInfo) : null,
          ),
        if (!simpleUi)
          IconButton(
            tooltip: 'Pantalla limpia (F)',
            icon: const Icon(Icons.fullscreen),
            onPressed: hasPhoto ? _toggleChrome : null,
          ),
        IconButton(tooltip: 'Acerca de Ajolote', icon: const Icon(Icons.help_outline), onPressed: _about),
      ],
    );
  }

  Widget _viewer() {
    final ed = _ed!;
    final size = ed.canvasSize;
    final crop = ed.doc.cropRect(ed.srcSize);
    return LayoutBuilder(
      builder: (context, c) {
        if (c.biggest != _viewport) {
          _viewport = c.biggest;
          if (_fitMode) WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
        }
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onDoubleTap: () => _fitMode ? _actualSize() : _fit(),
                // Android: tap the photo to hide/show the bars (gallery style); not while editing.
                onTap: simpleUi && !_editing ? _toggleChrome : null,
                // Press and hold the photo to compare with the original (not while a drag edits it).
                onLongPressStart: ed.cropping || ed.drawPreset != null || ed.brushing
                    ? null
                    : (_) => _setOriginal(true),
                onLongPressEnd: (_) => _setOriginal(false),
                onLongPressCancel: () => _setOriginal(false),
                child: InteractiveViewer(
                  transformationController: _tc,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  minScale: 0.01,
                  maxScale: 32,
                  // Drags edit the crop / draw / paint the matte instead.
                  panEnabled: !ed.cropping && ed.drawPreset == null && !ed.brushing,
                  onInteractionStart: (_) => _fitMode = false,
                  child: SizedBox(
                    width: size.width,
                    height: size.height,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _DocPainter(
                              _original ? ed.doc.copyWith(adjust: const {}, layers: const [], cutout: null) : ed.doc,
                              ed.sources,
                              cropped: !ed.cropping,
                            ),
                          ),
                        ),
                        if (ed.cropping)
                          Positioned.fill(
                            child: CropOverlay(
                              frame: size,
                              crop: crop,
                              aspect: ed.cropAspect,
                              viewScale: _scale,
                              onChanged: (r) => ed.setCrop(r),
                              onEnd: ed.commit,
                            ),
                          )
                        else if (ed.brushing)
                          Positioned.fill(child: _brush(ed, crop.topLeft - ed.doc.contentOffset(ed.srcSize)))
                        else if (ed.drawTemplate case final t?)
                          Positioned.fill(
                            child: DrawOverlay(
                              template: t,
                              cropOrigin: crop.topLeft - ed.doc.contentOffset(ed.srcSize),
                              onPreview: ed.previewDrawn,
                              onEnd: ed.commit,
                              onCancel: ed.cancelDrawn,
                            ),
                          )
                        else if (layerTools.contains(ed.tool))
                          Positioned.fill(
                            child: LayerOverlay(
                              layers: ed.doc.layers,
                              cropOrigin: crop.topLeft - ed.doc.contentOffset(ed.srcSize),
                              selectedId: ed.selectedId,
                              viewScale: _scale,
                              onSelect: ed.select,
                              onChanged: (l) => ed.updateLayer(l, commit: false),
                              onEnd: ed.commit,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_original)
              const Positioned(
                top: 12,
                left: 0,
                right: 0,
                child: Center(
                  child: Chip(avatar: Icon(Icons.compare, size: 18), label: Text('Original')),
                ),
              ),
            if (_chrome && !simpleUi) _zoomPill(),
            if (_loading)
              const Positioned(
                top: 8,
                right: 8,
                child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            if (_chrome && _photos.length > 1) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: _navButton(Icons.chevron_left, _index > 0 ? () => _show(_index - 1) : null),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: _navButton(Icons.chevron_right, _index < _photos.length - 1 ? () => _show(_index + 1) : null),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _brush(EditorController ed, Offset cropOrigin) {
    final toOriented = ed.doc.sourceToOriented(ed.srcSize);
    final inverse = Matrix4.inverted(toOriented);
    return BrushOverlay(
      toSource: (local) => MatrixUtils.transformPoint(inverse, local + cropOrigin),
      radius: ed.brushRadius * ed.doc.fillScale(ed.srcSize),
      viewScale: _scale,
      onStart: ed.beginStroke,
      onPoints: ed.brush,
      onEnd: (pts) => ed.brush(pts, commit: true),
    );
  }

  Widget _navButton(IconData icon, VoidCallback? onPressed) => Padding(
    padding: const EdgeInsets.all(8),
    child: simpleUi
        ? IconButton.filledTonal(icon: Icon(icon), onPressed: onPressed)
        // Desktop: a quiet translucent circle that does not compete with the photo.
        : IconButton(
            style: IconButton.styleFrom(
              shape: const CircleBorder(),
              backgroundColor: Colors.black.withValues(alpha: 0.35),
              foregroundColor: Colors.white,
              disabledBackgroundColor: Colors.transparent,
            ),
            icon: Icon(icon),
            onPressed: onPressed,
          ),
  );

  Widget _empty() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_loading)
          const CircularProgressIndicator()
        else ...[
          Image.asset('assets/brand/icon_256.png', width: 128, height: 128),
          const SizedBox(height: 12),
          Text('Ajolote', style: Theme.of(context).textTheme.headlineMedium),
          Text(
            'Edita, transforma, regenera.',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: _open, icon: const Icon(Icons.folder_open), label: const Text('Abrir imagen')),
          if (_fullUi) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _newComposition,
              icon: const Icon(Icons.dashboard_customize_outlined),
              label: const Text('Nueva composición'),
            ),
          ],
        ],
      ],
    ),
  );

  Widget _thumbStrip() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 84,
      color: simpleUi ? scheme.surfaceContainerLow : null,
      child: ListView.builder(
        controller: _strip,
        scrollDirection: Axis.horizontal,
        itemExtent: _thumbExtent,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        itemCount: _photos.length,
        itemBuilder: (_, i) {
          final ph = _photos[i];
          final future = _thumbs.putIfAbsent(
            ph,
            () => originalBytes(ph).then((b) => rs.thumbnail(bytes: b, maxSide: 128)),
          );
          return Tooltip(
            message: ph.name,
            waitDuration: const Duration(milliseconds: 600),
            child: InkWell(
              onTap: () => _show(i),
              child: Container(
                margin: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  border: Border.all(color: i == _index ? scheme.primary : Colors.transparent, width: 2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: FutureBuilder(
                    future: future,
                    builder: (_, s) => s.hasData
                        ? Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true)
                        : Icon(s.hasError ? Icons.broken_image_outlined : Icons.image_outlined, color: scheme.outline),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DocPainter extends CustomPainter {
  _DocPainter(this.doc, this.sources, {required this.cropped});
  final EditDoc doc;
  final RenderSources sources;
  final bool cropped;

  @override
  void paint(Canvas canvas, Size size) =>
      cropped ? paintFramed(canvas, doc, sources) : paintDoc(canvas, doc, sources, cropped: false);

  @override
  bool shouldRepaint(_DocPainter old) => old.doc != doc || old.sources != sources || old.cropped != cropped;
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({required this.photo, required this.loaded});
  final Photo photo;
  final LoadedPhoto loaded;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final info = loaded.info;
    final mp = info.width * info.height / 1e6;
    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 96, child: Text(k, style: t.bodySmall)),
          Expanded(child: SelectableText(v, style: t.bodyMedium)),
        ],
      ),
    );
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Información', style: t.titleMedium),
          const SizedBox(height: 8),
          row('Nombre', photo.name),
          row('Dimensiones', '${info.width} × ${info.height} px (${mp.toStringAsFixed(1)} MP)'),
          row('Formato', info.format),
          row('Tamaño', formatBytes(loaded.fileSize)),
          if (photo.path != null) row('Ruta', photo.path!),
          if (info.exif.isNotEmpty) ...[
            const Divider(height: 24),
            Text('EXIF', style: t.titleSmall),
            const SizedBox(height: 4),
            for (final f in info.exif) row(f.tag, f.value),
          ],
        ],
      ),
    );
  }
}
