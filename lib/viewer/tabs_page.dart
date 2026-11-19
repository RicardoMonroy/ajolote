import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../editor/editor_controller.dart';
import '../editor/ui_mode.dart';
import '../model/photo.dart';
import 'viewer_page.dart';

class _Tab {
  _Tab({this.path, this.photos, this.tool});
  final String? path;
  final List<Photo>? photos;
  final EditTool? tool;
  final key = GlobalKey<State<ViewerPage>>();
  String title = 'Nueva pestaña';
  bool dirty = false, chrome = true;
}

/// Desktop: several viewers side by side as tabs, each with its own photos and edits.
/// The simple (Android) UI keeps a single viewer.
class TabsPage extends StatefulWidget {
  const TabsPage({super.key, this.openPath});
  final String? openPath;

  @override
  State<TabsPage> createState() => _TabsPageState();
}

class _TabsPageState extends State<TabsPage> {
  late final _tabs = [_Tab(path: widget.openPath)];
  int _current = 0;

  bool get _enabled => !simpleUi;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  void _add({String? path, List<Photo>? photos, EditTool? tool}) => setState(() {
    _tabs.add(_Tab(path: path, photos: photos, tool: tool));
    _current = _tabs.length - 1;
  });

  void _select(int i) => setState(() => _current = i % _tabs.length);

  Future<void> _close(int i) async {
    final t = _tabs[i];
    if (t.dirty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Cerrar sin guardar?'),
          content: Text('«${t.title}» tiene cambios sin guardar. Se perderán.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Cerrar')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      _tabs.removeAt(i);
      if (_tabs.isEmpty) _tabs.add(_Tab());
      if (_current >= i && _current > 0) _current--;
    });
  }

  bool _onKey(KeyEvent e) {
    if (!_enabled || e is KeyUpEvent || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final kb = HardwareKeyboard.instance;
    if (!kb.isControlPressed) return false;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.keyT) {
      _add();
    } else if (k == LogicalKeyboardKey.keyW) {
      _close(_current);
    } else if (k == LogicalKeyboardKey.tab) {
      _select(_current + (kb.isShiftPressed ? _tabs.length - 1 : 1));
    } else {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return ViewerPage(openPath: widget.openPath);
    return Column(
      children: [
        if (_tabs[_current].chrome) _strip(), // hidden with the viewer's clean screen (F)
        Expanded(
          child: IndexedStack(
            index: _current,
            children: [
              for (final (i, t) in _tabs.indexed)
                ViewerPage(
                  key: t.key,
                  openPath: t.path,
                  photos: t.photos,
                  startTool: t.tool,
                  active: i == _current,
                  onStatus: (title, dirty, chrome) => setState(() {
                    t.title = title;
                    t.dirty = dirty;
                    t.chrome = chrome;
                  }),
                  onOpenElsewhere: (photos, path, tool) =>
                      _add(path: path, photos: path == null ? photos : null, tool: tool),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _strip() {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLowest,
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: 8, top: 6),
                children: [
                  for (final (i, t) in _tabs.indexed)
                    InkWell(
                      onTap: () => _select(i),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 220),
                        margin: const EdgeInsets.only(right: 2),
                        padding: const EdgeInsets.only(left: 14, right: 4),
                        // The active tab joins the toolbar below it.
                        decoration: BoxDecoration(
                          color: i == _current ? scheme.surface : null,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '${t.title}${t.dirty ? ' •' : ''}',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: i == _current ? null : scheme.onSurfaceVariant),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Cerrar pestaña (Ctrl+W)',
                              visualDensity: VisualDensity.compact,
                              iconSize: 16,
                              icon: const Icon(Icons.close),
                              onPressed: () => _close(i),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Nueva pestaña (Ctrl+T)',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add),
              onPressed: _add,
            ),
          ],
        ),
      ),
    );
  }
}
