import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Output size for a destination (social network, cover, ...).
class SizePreset {
  const SizePreset(this.name, this.width, this.height);
  final String name;
  final int width, height;

  double get aspect => width / height;
  String get label => '$name · $width×$height';

  Map<String, Object> toJson() => {'name': name, 'width': width, 'height': height};
  factory SizePreset.fromJson(Map<String, dynamic> j) =>
      SizePreset(j['name'] as String, j['width'] as int, j['height'] as int);

  @override
  bool operator ==(Object other) =>
      other is SizePreset && other.name == name && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(name, width, height);
}

/// shortcut: sizes as recommended by each network in 2025-2026; they change, users can add their own.
const socialPresets = [
  SizePreset('YouTube miniatura', 1280, 720),
  SizePreset('YouTube banner', 2560, 1440),
  SizePreset('Instagram cuadrado', 1080, 1080),
  SizePreset('Instagram vertical 4:5', 1080, 1350),
  SizePreset('Instagram vertical 3:4', 1080, 1440),
  SizePreset('Historia / Reel / TikTok', 1080, 1920),
  SizePreset('Facebook portada', 1640, 624),
  SizePreset('Facebook publicación', 1200, 630),
  SizePreset('X encabezado', 1500, 500),
  SizePreset('X publicación', 1600, 900),
  SizePreset('LinkedIn banner', 1584, 396),
  SizePreset('LinkedIn publicación', 1200, 627),
  SizePreset('Pinterest', 1000, 1500),
  SizePreset('Vista previa de enlace (OG)', 1200, 630),
];

/// User presets, stored as JSON in the app support folder.
class CustomPresets {
  CustomPresets([this.dirOverride]);

  /// For tests.
  final String? dirOverride;

  Future<File> _file() async {
    final dir = dirOverride ?? (await getApplicationSupportDirectory()).path;
    return File(p.join(dir, 'size_presets.json'));
  }

  Future<List<SizePreset>> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return [];
      final list = jsonDecode(await f.readAsString()) as List;
      return [for (final j in list) SizePreset.fromJson(j as Map<String, dynamic>)];
    } on FormatException {
      return []; // corrupt file: start over rather than crash
    }
  }

  Future<void> save(List<SizePreset> presets) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    // Write-then-rename so a crash never leaves a half-written file.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final x in presets) x.toJson()]));
    await tmp.rename(f.path);
  }
}
