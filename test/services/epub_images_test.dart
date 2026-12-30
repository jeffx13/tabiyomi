import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/epub_images.dart';

import '../support/test_paths.dart';

void main() {
  test('reads only the images a section points to', () {
    final dir = testFolder();
    final archive = Archive()
      ..addFile(
        ArchiveFile.bytes('OEBPS/images/a.png', Uint8List.fromList([1])),
      )
      ..addFile(
        ArchiveFile.bytes('OEBPS/images/b c.jpg', Uint8List.fromList([2])),
      )
      ..addFile(ArchiveFile.bytes('OEBPS/images/unused.png', Uint8List(3)))
      ..addFile(ArchiveFile.bytes('OEBPS/style.css', Uint8List(3)));
    final epub = File('${dir.path}/book.epub')
      ..writeAsBytesSync(ZipEncoder().encode(archive));

    final images = epubImagesUsedBy(
      epub.path,
      '<img src="images/a.png"><img src="../images/b%20c.jpg">',
    );

    expect(images.map((i) => i.name), [
      'OEBPS/images/a.png',
      'OEBPS/images/b c.jpg',
    ]);
    expect(images.first.content, [1]);
  });
}
