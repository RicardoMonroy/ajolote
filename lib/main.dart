import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'editor/render.dart';
import 'model/photo.dart';
import 'src/rust/frb_generated.dart';
import 'viewer/tabs_page.dart';

/// Desktop: `ajolote foto.jpg` (or `proyecto.ajolote`) opens it, with its folder siblings in the strip.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  _registerLicenses();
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

/// Bundled pieces whose licences are not in pub's list (shown in Acerca de → Licencias).
void _registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
      ['BiRefNet (modelo para quitar fondo)'],
      '''MIT License

Copyright (c) 2024 ZhengPeng (github.com/ZhengPeng7/BiRefNet). Exportación ONNX a 512 px: studioludens/birefnet-lite-512.

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.''',
    );
    yield const LicenseEntryWithLineBreaks(
      ['ONNX Runtime'],
      '''MIT License

Copyright (c) Microsoft Corporation. Rust bindings: ort (pyke), MIT OR Apache-2.0.

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.''',
    );
  });
}

/// Brand colours (docs/DISENO.md).
const axolotlPink = Color(0xFFF4A6B8), waterGreen = Color(0xFF2EC4B6), graphite = Color(0xFF1E1E24);

/// Dark, near-neutral theme so the UI does not tint how the photo's colours are judged.
ThemeData _theme() {
  final scheme = ColorScheme.fromSeed(seedColor: axolotlPink, brightness: Brightness.dark).copyWith(
    primary: axolotlPink,
    onPrimary: const Color(0xFF3A1020),
    secondary: waterGreen,
    onSecondary: const Color(0xFF00201D),
    surface: graphite,
    surfaceContainerLowest: const Color(0xFF121216),
    surfaceContainerLow: const Color(0xFF19191E),
    surfaceContainer: const Color(0xFF222228),
    surfaceContainerHigh: const Color(0xFF2A2A31),
  );
  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFF16161B),
    appBarTheme: const AppBarTheme(backgroundColor: graphite, surfaceTintColor: Colors.transparent, centerTitle: false),
    dialogTheme: DialogThemeData(backgroundColor: scheme.surfaceContainerHigh, shape: rounded),
    chipTheme: ChipThemeData(
      shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: const StadiumBorder())),
    sliderTheme: const SliderThemeData(showValueIndicator: ShowValueIndicator.onDrag),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 500)),
  );
}
