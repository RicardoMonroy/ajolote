import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Extensions the Rust decoder (`image` crate, default features) can open.
/// shortcut: hand-kept list, update when adding codecs (AVIF/HEIC come in a later phase).
const imageExtensions = [
  'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'tif', 'tiff', 'ico', //
  'tga', 'qoi', 'pnm', 'ppm', 'pgm', 'pbm', 'hdr', 'exr', 'dds',
];

/// Images plus `.ajolote` projects.
const openableExtensions = [...imageExtensions, 'ajolote'];

bool isOpenablePath(String path) => openableExtensions.contains(p.extension(path).replaceFirst('.', '').toLowerCase());

/// An image the viewer can show: a file on disk (desktop) or picked bytes (Android content URI).
class Photo {
  Photo({required this.name, required this.read, this.path});

  factory Photo.file(String path) => Photo(name: p.basename(path), path: path, read: () => File(path).readAsBytes());

  final String name;
  final String? path;
  final Future<Uint8List> Function() read;
}

/// Images in the same folder as [path], sorted by name (case-insensitive).
List<Photo> folderPhotos(String path) {
  final files =
      Directory(p.dirname(path)).listSync().whereType<File>().map((f) => f.path).where(isOpenablePath).toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return files.map(Photo.file).toList();
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB'];
  var v = bytes / 1024;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v < 10 ? 2 : 1)} ${units[i]}';
}

/// Scale that fits [image] inside [viewport] without enlarging small images.
double fitScale(double vw, double vh, double iw, double ih) => math.min(1.0, math.min(vw / iw, vh / ih));
