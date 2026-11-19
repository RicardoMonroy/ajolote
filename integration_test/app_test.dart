import 'dart:io';

import 'package:ajolote/editor/render.dart';
import 'package:ajolote/editor/ui_mode.dart';
import 'package:ajolote/main.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'package:ajolote/src/rust/api/imaging.dart';
import 'package:ajolote/src/rust/frb_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await RustLib.init();
    await loadShaders();
  });

  test('Rust bridge: PNG encode/decode roundtrip', () async {
    final rgba = Uint8List.fromList([255, 0, 0, 255, 0, 255, 0, 128]);
    final png = await encodeImage(rgba: rgba, width: 2, height: 1, format: 'png', quality: 90);
    final back = await decodeImage(bytes: png);
    expect([back.width, back.height], [2, 1]);
    expect(back.rgba, rgba);
  });

  testWidgets('Viewer: open folder, info panel, keyboard navigation and zoom', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_it');
    addTearDown(() => dir.deleteSync(recursive: true));
    Future<void> png(String name, int w, int h) async {
      final bytes = await encodeImage(rgba: Uint8List(w * h * 4), width: w, height: h, format: 'png', quality: 90);
      File(p.join(dir.path, name)).writeAsBytesSync(bytes);
    }

    await png('a.png', 3000, 2000);
    await png('b.png', 10, 20);
    File(p.join(dir.path, 'notas.txt')).writeAsStringSync('x');

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 'a.png')));
    await waitFor(find.textContaining('1 de 2'));

    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await waitFor(find.text('3000 × 2000 px (6.0 MP)'));

    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await waitFor(find.text('100%'));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    // Fit shrinks a 3000x2000 image below 100% in any normal window.
    await waitFor(find.byWidgetPredicate((w) => w is Text && RegExp(r'^\d{1,2}%$').hasMatch(w.data ?? '')));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await waitFor(find.textContaining('2 de 2'));
    await waitFor(find.text('10 × 20 px (0.0 MP)'));
  });

  testWidgets('Editor: crop to 1:1, undo/redo, edited marker', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_ed');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bytes = await encodeImage(
      rgba: Uint8List(400 * 200 * 4),
      width: 400,
      height: 200,
      format: 'png',
      quality: 90,
    );
    File(p.join(dir.path, 'x.png')).writeAsBytesSync(bytes);

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 'x.png')));
    await waitFor(find.byType(InteractiveViewer)); // photo decoded
    expect(find.textContaining('x.png •'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await waitFor(find.text('Exposición'));
    await tester.tap(find.byTooltip('Recortar'));
    await tester.pump();
    await tester.tap(find.text('1:1'));
    await tester.pump();
    await tester.tap(find.text('Listo'));
    await waitFor(find.textContaining('x.png •'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    for (var i = 0; i < 50 && find.textContaining('x.png •').evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('x.png •'), findsNothing);
    await tester.tap(find.byTooltip('Rehacer (Ctrl+Shift+Z)'));
    await waitFor(find.textContaining('x.png •'));
  });

  testWidgets('Draw: drag an arrow, duplicate with Ctrl+D, undo', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_draw');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bytes = await encodeImage(
      rgba: Uint8List(400 * 200 * 4),
      width: 400,
      height: 200,
      format: 'png',
      quality: 90,
    );
    File(p.join(dir.path, 'd.png')).writeAsBytesSync(bytes);

    Future<void> waitFor(Finder f, {int count = 1}) async {
      for (var i = 0; i < 100 && f.evaluate().length != count; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsNWidgets(count));
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 'd.png')));
    await waitFor(find.byType(InteractiveViewer));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pump();
    await tester.tap(find.byTooltip('Dibujar'));
    await tester.pump();
    await tester.tap(find.byTooltip('Flecha'));
    await tester.pump();

    final center = tester.getCenter(find.byType(InteractiveViewer));
    await tester.dragFrom(center - const Offset(100, 0), const Offset(200, 40));
    await waitFor(find.widgetWithText(ListTile, 'Flecha'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await waitFor(find.widgetWithText(ListTile, 'Flecha'), count: 2);

    await tester.tap(find.byTooltip('Deshacer (Ctrl+Z)'));
    await waitFor(find.widgetWithText(ListTile, 'Flecha'));
  });

  testWidgets('Export dialog: live size, format switch, close', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_exp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bytes = await encodeImage(
      rgba: Uint8List(300 * 200 * 4),
      width: 300,
      height: 200,
      format: 'png',
      quality: 90,
    );
    File(p.join(dir.path, 'e.png')).writeAsBytesSync(bytes);

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 150 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 'e.png')));
    await waitFor(find.byType(InteractiveViewer));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await waitFor(find.text('Exportar'));
    await waitFor(find.textContaining('original'));
    expect(find.text('300 × 200 px'), findsOneWidget);
    expect(find.text('Antes'), findsOneWidget, reason: 'PNG result is previewable');

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WebP — web, más ligero que JPG').last);
    await tester.pump();
    await waitFor(find.text('Sin pérdida'));
    await waitFor(find.textContaining('original'));

    await tester.tap(find.text('Cancelar'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Exportar'), findsNothing);
  });

  testWidgets('Background removal: real model on a disc, then export defaults to PNG', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_bg');
    addTearDown(() => dir.deleteSync(recursive: true));
    const w = 320, h = 240;
    final rgba = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final disc = (x - 160) * (x - 160) + (y - 120) * (y - 120) < 70 * 70;
        rgba.setAll((y * w + x) * 4, disc ? [220, 30, 40, 255] : [235, 235, 235, 255]);
      }
    }
    final jpg = await encodeImage(rgba: rgba, width: w, height: h, format: 'jpg', quality: 90);
    File(p.join(dir.path, 'disc.jpg')).writeAsBytesSync(jpg);

    Future<void> waitFor(Finder f, {int tries = 150}) async {
      for (var i = 0; i < tries && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 'disc.jpg')));
    await waitFor(find.byType(InteractiveViewer));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pump();
    // Android (simple UI) shows labelled tool buttons instead of icon tooltips.
    await tester.tap(simpleUi ? find.text('Fondo') : find.byTooltip('Fondo'));
    await tester.pump();
    await tester.tap(find.text('Quitar fondo'));
    final t = Stopwatch()..start();
    await waitFor(find.text('Desenfocado'), tries: 1200);
    debugPrint('background removal took ${t.elapsed}');
    expect(find.text('Transparente'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await waitFor(find.text('Exportar'));
    expect(
      find.text(simpleUi ? 'Sin pérdida, con transparencia' : 'PNG — sin pérdida, transparencia'),
      findsOneWidget,
      reason: 'JPG source, transparent cutout',
    );
    await waitFor(find.textContaining('original'));
    await tester.tap(find.text('Cancelar'));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('Tabs: new, switch, edits kept per tab, close asks when unsaved', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_tabs');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = await encodeImage(rgba: Uint8List(40 * 30 * 4), width: 40, height: 30, format: 'png', quality: 90);
    File(p.join(dir.path, 't.png')).writeAsBytesSync(png);

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 150 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    Future<void> ctrl(LogicalKeyboardKey k) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(k);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 't.png')));
    await waitFor(find.byType(InteractiveViewer));
    // Edit: rotate via the crop tool.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await waitFor(find.text('Exposición'));
    await tester.tap(find.byTooltip('Recortar'));
    await tester.pump();
    await tester.tap(find.text('1:1'));
    await waitFor(find.text('t.png •'));

    await ctrl(LogicalKeyboardKey.keyT);
    await waitFor(find.text('Abrir imagen'));
    expect(find.text('Nueva pestaña'), findsOneWidget);
    await ctrl(LogicalKeyboardKey.tab);
    expect(find.text('t.png •'), findsWidgets, reason: 'edits survive switching tabs');

    // Close the edited tab: asks first; cancel keeps it.
    await ctrl(LogicalKeyboardKey.keyW);
    await waitFor(find.text('¿Cerrar sin guardar?'));
    await tester.tap(find.text('Cancelar'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('t.png •'), findsWidgets);
    await ctrl(LogicalKeyboardKey.keyW);
    await waitFor(find.text('¿Cerrar sin guardar?'));
    await tester.tap(find.text('Cerrar'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('t.png •'), findsNothing);
    expect(find.text('Nueva pestaña'), findsOneWidget);
  });

  testWidgets('Batch: black-and-white filter applied to every photo of the folder', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_batch');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final (name, w, h) in [('a.png', 60, 40), ('b.png', 30, 50), ('c.png', 20, 20)]) {
      final rgba = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        rgba.setAll(i * 4, [200, 40, 30, 255]);
      }
      final png = await encodeImage(rgba: rgba, width: w, height: h, format: 'png', quality: 90);
      File(p.join(dir.path, name)).writeAsBytesSync(png);
    }

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 300 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 'a.png')));
    await waitFor(find.byType(InteractiveViewer));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await waitFor(find.text('Exposición'));
    await tester.tap(find.byTooltip('Filtros'));
    await tester.pump();
    await tester.tap(find.text('Blanco y negro'));
    await tester.pump();

    await tester.tap(find.byTooltip('Procesar en lote (Ctrl+B)'));
    await waitFor(find.text('Procesar 3 fotos'));
    await tester.tap(find.text('Procesar'));
    await waitFor(find.textContaining('Listo: 3 de 3'));

    final out = Directory(p.join(dir.path, 'ajolote')).listSync().map((f) => p.basename(f.path)).toList()..sort();
    expect(out, ['a.jpg', 'b.jpg', 'c.jpg']);
    final b = await decodeImage(bytes: File(p.join(dir.path, 'ajolote', 'b.jpg')).readAsBytesSync());
    expect([b.width, b.height], [30, 50]);
    final px = b.rgba.sublist(0, 3);
    expect((px[0] - px[1]).abs() + (px[1] - px[2]).abs(), lessThan(8), reason: 'grey: $px');
    await tester.tap(find.text('Cerrar'));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('Composition: Ctrl+N makes a canvas in a new tab with the image tool open', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_comp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = await encodeImage(rgba: Uint8List(8 * 8 * 4), width: 8, height: 8, format: 'png', quality: 90);
    File(p.join(dir.path, 'f.png')).writeAsBytesSync(png);

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 150 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 'f.png')));
    await waitFor(find.byType(InteractiveViewer));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await waitFor(find.text('Nueva composición'));
    await tester.enterText(find.widgetWithText(TextField, 'Ancho'), '640');
    await tester.enterText(find.widgetWithText(TextField, 'Alto'), '480');
    await tester.tap(find.text('Crear'));
    await waitFor(find.text('Añadir imagen…'));
    expect(find.textContaining('Composición 640×480.png'), findsWidgets);
    expect(find.text('f.png'), findsOneWidget, reason: 'first tab kept');
  });

  testWidgets('Simple (Android) UI: few labelled tools, short sliders and drawings, one-tap export', (tester) async {
    final wasSimple = simpleUi;
    simpleUi = true;
    addTearDown(() => simpleUi = wasSimple);
    final dir = Directory.systemTemp.createTempSync('ajolote_simple');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = await encodeImage(rgba: Uint8List(64 * 48 * 4), width: 64, height: 48, format: 'png', quality: 90);
    File(p.join(dir.path, 's.png')).writeAsBytesSync(png);

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 150 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 's.png')));
    await waitFor(find.byType(InteractiveViewer));
    expect(find.byTooltip('Información (I)'), findsNothing);
    await tester.tap(find.byTooltip('Editar (E)'));
    await waitFor(find.text('Brillo'));
    expect(find.text('Exposición'), findsNothing, reason: 'only the four simple sliders');
    expect(find.text('Blanco y negro'), findsOneWidget, reason: 'filters live in Ajustes');
    for (final label in ['Recortar', 'Ajustes', 'Fondo', 'Dibujar', 'Texto', 'Stickers', 'Tamaño']) {
      expect(find.text(label), findsWidgets);
    }
    await tester.tap(find.text('Dibujar'));
    await tester.pump();
    expect(find.byTooltip('Flecha'), findsOneWidget);
    expect(find.byTooltip('Estrella'), findsNothing);
    expect(find.text('Relleno'), findsNothing);

    // Stickers: built-in SVGs, one tap adds a resizable picture layer.
    await tester.tap(find.text('Stickers'));
    await waitFor(find.byTooltip('Sonrisa'));
    await tester.tap(find.text('Útiles'));
    await waitFor(find.byTooltip('Flecha'));
    await tester.tap(find.byTooltip('Flecha'));
    await waitFor(find.textContaining('s.png •')); // layer added (the list may be below the fold on a phone)

    await tester.tap(find.byTooltip('Guardar como (Ctrl+S)'));
    await waitFor(find.text('Exportar'));
    for (final label in ['Alta', 'Normal', 'Ligera', 'PNG']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Formato'), findsNothing);
    await tester.tap(find.text('Ligera'));
    await waitFor(find.text('WebP, la más pequeña'));
    await waitFor(find.textContaining('original'));
    await tester.tap(find.text('Cancelar'));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('Compare: hold backslash or the button shows the original; edited tools get a dot', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_cmp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = await encodeImage(rgba: Uint8List(32 * 32 * 4), width: 32, height: 32, format: 'png', quality: 90);
    File(p.join(dir.path, 'c.png')).writeAsBytesSync(png);

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 150 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    await tester.pumpWidget(App(openPath: p.join(dir.path, 'c.png')));
    await waitFor(find.byType(InteractiveViewer));
    expect(find.byIcon(Icons.compare), findsNothing, reason: 'nothing to compare yet');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await waitFor(find.text('Exposición'));
    Badge badge(String tooltip) =>
        tester.widget<Badge>(find.descendant(of: find.byTooltip(tooltip), matching: find.byType(Badge)));
    expect(badge('Ajustes').isLabelVisible, isFalse);
    await tester.tap(find.byTooltip('Filtros'));
    await tester.pump();
    await tester.tap(find.text('Vívido'));
    await tester.pump();
    expect(badge('Ajustes').isLabelVisible, isTrue);
    expect(badge('Recortar').isLabelVisible, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.backslash);
    await tester.pump();
    expect(find.widgetWithText(Chip, 'Original'), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.backslash);
    await tester.pump();
    expect(find.widgetWithText(Chip, 'Original'), findsNothing);

    final g = await tester.startGesture(tester.getCenter(find.byIcon(Icons.compare)));
    await tester.pump();
    expect(find.widgetWithText(Chip, 'Original'), findsOneWidget);
    await g.up();
    await tester.pump();
    expect(find.widgetWithText(Chip, 'Original'), findsNothing);
  });

  testWidgets('Drop: files open (folder in the strip); with the Imagen tool they become layers', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_drop');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = await encodeImage(rgba: Uint8List(16 * 16 * 4), width: 16, height: 16, format: 'png', quality: 90);
    for (final n in ['uno.png', 'dos.png']) {
      File(p.join(dir.path, n)).writeAsBytesSync(png);
    }
    File(p.join(dir.path, 'nota.txt')).writeAsStringSync('x');

    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 150 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    Future<void> drop(List<String> names) async {
      final target = tester.widget<DropTarget>(find.byType(DropTarget).first);
      target.onDragDone!(
        DropDoneDetails(
          files: [for (final n in names) DropItemFile(p.join(dir.path, n))],
          localPosition: Offset.zero,
          globalPosition: Offset.zero,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }

    await tester.pumpWidget(const App());
    await waitFor(find.text('Abrir imagen'));
    await drop(['nota.txt']);
    await waitFor(find.textContaining('No hay imágenes compatibles'));
    await drop(['uno.png']);
    await waitFor(find.byType(InteractiveViewer));
    expect(find.textContaining('uno.png'), findsWidgets);
    expect(find.textContaining('2 de 2'), findsOneWidget, reason: 'folder siblings in the strip, sorted');

    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await waitFor(find.text('Exposición'));
    await tester.tap(find.byTooltip('Imagen'));
    await tester.pump();
    await drop(['dos.png']);
    await waitFor(find.widgetWithText(ListTile, 'Imagen'));
  });

  testWidgets('Share: export dialog offers Compartir where the system share sheet takes files', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ajolote_share');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = await encodeImage(rgba: Uint8List(16 * 16 * 4), width: 16, height: 16, format: 'png', quality: 90);
    File(p.join(dir.path, 's.png')).writeAsBytesSync(png);
    await tester.pumpWidget(App(openPath: p.join(dir.path, 's.png')));
    for (var i = 0; i < 100 && find.byType(InteractiveViewer).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.byTooltip('Guardar como (Ctrl+S)'));
    for (var i = 0; i < 100 && find.text('Exportar').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Compartir'), Platform.isLinux ? findsNothing : findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pump(const Duration(milliseconds: 300));
  });
}
