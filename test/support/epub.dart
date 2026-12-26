import 'dart:io';

import 'package:archive/archive.dart';

File writeEpub(
  String path,
  String title, {
  List<int> chapters = const [1, 2],
  List<int>? listed,
}) {
  final archive = Archive()
    ..addFile(ArchiveFile.string('mimetype', 'application/epub+zip'))
    ..addFile(
      ArchiveFile.string('META-INF/container.xml', '''
<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>'''),
    )
    ..addFile(
      ArchiveFile.string('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:identifier id="id">$title</dc:identifier><dc:title>$title</dc:title><dc:language>en</dc:language>
</metadata>
<manifest>
<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
${chapters.map((i) => '<item id="c$i" href="c$i.xhtml" media-type="application/xhtml+xml"/>').join()}
</manifest>
<spine>${chapters.map((i) => '<itemref idref="c$i"/>').join()}</spine>
</package>'''),
    )
    ..addFile(
      ArchiveFile.string('OEBPS/nav.xhtml', '''
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head>
<body><nav epub:type="toc"><ol>
${(listed ?? chapters).map((i) => '<li><a href="c$i.xhtml">Chapter $i</a></li>').join()}
</ol></nav></body></html>'''),
    );
  for (final i in chapters) {
    archive.addFile(
      ArchiveFile.string('OEBPS/c$i.xhtml', '''
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Chapter $i</title></head>
<body><h1>Chapter $i</h1><p>Text of chapter $i.</p></body></html>'''),
    );
  }
  return File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(ZipEncoder().encode(archive));
}
