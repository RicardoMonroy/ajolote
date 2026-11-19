import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../model/edit.dart';
import '../src/rust/api/segment.dart' as rs;

/// BiRefNet-lite (MIT), shipped inside the app: background removal never needs a connection.
// Name carries the export size: the Android copy is cached by name, so a new model needs a new name.
const modelAsset = 'assets/models/birefnet_lite_512.onnx';

/// Path to the model on disk. Desktop bundles keep assets as plain files; elsewhere (Android)
/// the asset is copied once to the app support folder.
Future<String> modelPath() async {
  final exe = File(Platform.resolvedExecutable).parent.path;
  final bundled = switch (Platform.operatingSystem) {
    'linux' || 'windows' => p.join(exe, 'data', 'flutter_assets', modelAsset),
    'macos' => p.join(exe, '..', 'Frameworks', 'App.framework', 'Resources', 'flutter_assets', modelAsset),
    _ => null,
  };
  if (bundled != null && File(bundled).existsSync()) return bundled;
  final f = File(p.join((await getApplicationSupportDirectory()).path, modelAsset));
  if (f.existsSync()) return f.path;
  await f.parent.create(recursive: true);
  final data = await rootBundle.load(modelAsset);
  // Write-then-rename: a half-copied model must never look complete.
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
  await tmp.rename(f.path);
  return f.path;
}

/// AI matte of [img] (use the preview proxy: the model works at 1024 px anyway).
Future<Matte> segment(ui.Image img) async {
  await rs.segmentLoad(modelPath: await modelPath());
  final rgba = await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  final alpha = await rs.segmentForeground(rgba: rgba!.buffer.asUint8List(), width: img.width, height: img.height);
  return Matte(img.width, img.height, alpha);
}

/// Matte as an image whose alpha is the matte (for BlendMode.dstIn).
Future<ui.Image> matteImage(Matte m) async {
  final rgba = Uint8List(m.alpha.length * 4)..fillRange(0, m.alpha.length * 4, 255);
  for (var i = 0; i < m.alpha.length; i++) {
    rgba[i * 4 + 3] = m.alpha[i];
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final desc = ui.ImageDescriptor.raw(buffer, width: m.width, height: m.height, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  return frame.image;
}
