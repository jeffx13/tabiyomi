import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/book_reader/paragraph_translations.dart';
import 'package:mangayomi/utils/whole_file.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('whole_file'));
  tearDown(() => folder.deleteSync(recursive: true));

  test('the last of many writes at once is what stays', () async {
    final file = File('${folder.path}/new/state.json');
    await Future.wait([
      for (var i = 0; i < 20; i++) file.writeWholeString('$i' * (4000 - i)),
    ]);
    expect(file.readAsStringSync(), '19' * 3981);
    expect(file.parent.listSync(), hasLength(1));
  });

  test(
    'a write that fails leaves what was there, and the next goes on',
    () async {
      final file = File('${folder.path}/state.json')..writeAsStringSync('kept');
      final inTheWay = Directory('${file.path}.part')..createSync();
      final failed = file.writeWholeString('lost');
      await expectLater(failed, throwsA(isA<FileSystemException>()));
      expect(() => file.writeWholeStringSync('lost'), throwsA(anything));
      expect(file.readAsStringSync(), 'kept');

      inTheWay.deleteSync();
      await file.writeWhole('next'.codeUnits);
      expect(file.readAsStringSync(), 'next');
    },
  );

  test('translations that end together are all kept', () async {
    final file = File('${folder.path}/1.en.json');
    await Future.wait([
      for (var i = 0; i < 8; i++) saveTranslations(file, {'$i': 'line $i'}),
    ]);
    expect(await readTranslations(file), hasLength(8));
  });
}
