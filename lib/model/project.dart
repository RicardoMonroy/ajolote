import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'edit.dart';
import 'photo.dart';

/// `.ajolote` project: zip with `doc.json` (edit recipe), `original.<ext>` (untouched source bytes)
/// and, with background removal, `matte.bin` (see [Matte.toBytes]) and `background.img`;
/// pictures of image layers go in `images/<asset>`.
const projectExtension = 'ajolote';

bool isProjectName(String name) => p.extension(name).toLowerCase() == '.$projectExtension';

Uint8List encodeProject(
  Uint8List original,
  String originalName,
  EditDoc doc, {
  Matte? matte,
  Uint8List? background,
  Map<String, Uint8List> images = const {},
}) {
  final archive = Archive()
    ..add(ArchiveFile.string('doc.json', jsonEncode({'version': 1, 'doc': doc.toJson()})))
    ..add(ArchiveFile.bytes('original${p.extension(originalName).toLowerCase()}', original));
  if (matte != null) archive.add(ArchiveFile.bytes('matte.bin', matte.toBytes()));
  // Extension only matters to humans unzipping it; the decoder sniffs the format.
  if (background != null) archive.add(ArchiveFile.bytes('background.img', background));
  // Only pictures still used by a layer.
  for (final a in {
    for (final l in doc.layers)
      if (l.kind == LayerKind.image) l.asset,
  }) {
    if (images[a] case final b?) archive.add(ArchiveFile.bytes('images/$a', b));
  }
  return ZipEncoder().encodeBytes(archive);
}

/// Returns the original image bytes, its stored name (`original.<ext>`), the edit recipe, the
/// matte, the background image and the layer pictures. Throws [FormatException] if not a project.
(Uint8List, String, EditDoc, Matte?, Uint8List?, Map<String, Uint8List>) decodeProject(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final docFile = archive.find('doc.json');
  final original = archive.files.where((f) => f.name.startsWith('original')).firstOrNull;
  if (docFile == null || original == null) throw const FormatException('No es un proyecto de Ajolote');
  final json = jsonDecode(utf8.decode(docFile.content)) as Map<String, dynamic>;
  final matte = archive.find('matte.bin'), bg = archive.find('background.img');
  return (
    original.content,
    original.name,
    EditDoc.fromJson(json['doc'] as Map<String, dynamic>),
    matte == null ? null : Matte.fromBytes(matte.content),
    bg?.content,
    {
      for (final f in archive.files)
        if (f.isFile && f.name.startsWith('images/')) f.name.substring('images/'.length): f.content,
    },
  );
}

/// Original image bytes of [photo] (unwraps `.ajolote` projects).
Future<Uint8List> originalBytes(Photo photo) async {
  final b = await photo.read();
  return isProjectName(photo.name) ? decodeProject(b).$1 : b;
}
