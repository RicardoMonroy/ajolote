import 'dart:io';

import 'package:ajolote/model/photo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('fitScale reduces big images and never enlarges small ones', () {
    expect(fitScale(800, 600, 1600, 1200), 0.5);
    expect(fitScale(800, 600, 400, 300), 1.0);
    expect(fitScale(800, 600, 800, 1200), 0.5);
  });

  test('formatBytes', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(1536), '1.50 KB');
    expect(formatBytes(25 * 1024 * 1024), '25.0 MB');
  });

  test('folderPhotos lists only images, sorted case-insensitive', () {
    final dir = Directory.systemTemp.createTempSync('ajolote');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final n in ['b.PNG', 'a.jpg', 'notes.txt', 'C.webp']) {
      File(p.join(dir.path, n)).writeAsStringSync('x');
    }
    final names = folderPhotos(p.join(dir.path, 'a.jpg')).map((e) => e.name).toList();
    expect(names, ['a.jpg', 'b.PNG', 'C.webp']);
  });
}
