import 'dart:io';

import 'package:flutter/material.dart';

import 'editor/render.dart';
import 'model/photo.dart';
import 'src/rust/frb_generated.dart';
import 'viewer/tabs_page.dart';

/// Desktop: `ajolote foto.jpg` (or `proyecto.ajolote`) opens it, with its folder siblings in the strip.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  await loadShaders();
  final path = args.where((a) => isOpenablePath(a) && File(a).existsSync()).firstOrNull;
  runApp(App(openPath: path == null ? null : File(path).absolute.path));
}

class App extends StatelessWidget {
  const App({super.key, this.openPath});
  final String? openPath;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Ajolote',
    debugShowCheckedModeBanner: false,
    theme: _theme(),
    home: TabsPage(openPath: openPath),
  );
}

/// Dark theme: axolotl pink accent, water-green secondary, graphite surfaces.
ThemeData _theme() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFFF4A6B8), brightness: Brightness.dark).copyWith(
    primary: const Color(0xFFF4A6B8),
    onPrimary: const Color(0xFF3A1020),
    secondary: const Color(0xFF2EC4B6),
    surface: const Color(0xFF1E1E24),
  );
  return ThemeData(colorScheme: scheme, scaffoldBackgroundColor: const Color(0xFF16161B));
}
