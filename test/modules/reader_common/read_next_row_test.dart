import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/reader_common/widgets/read_next_row.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  setUp(openTestDb);

  testWidgets('the end of a title offers another at its first unread chapter', (
    tester,
  ) async {
    Manga title(String name) => testManga(
      name: name,
      source: 'src',
      sourceId: 1,
      status: Status.unknown,
      isLocalArchive: true,
    );
    final ended = title('Ended'), other = title('Another');
    isar.writeTxnSync(() {
      isar.mangas.putSync(ended);
      isar.mangas.putSync(other);
      for (final (name, read) in [('Chapter 1', true), ('Chapter 2', false)]) {
        final chapter = Chapter(mangaId: other.id, name: name, isRead: read)
          ..manga.value = other;
        isar.chapters.putSync(chapter);
        chapter.manga.saveSync();
      }
    });
    final opened = <String?>[];
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: ReadNextRow(
              after: ended,
              onOpen: (chapter) => opened.add(chapter.name),
            ),
          ),
        ),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('Another').evaluate().isNotEmpty,
      what: 'the titles to read next',
    );
    expect(find.text('1 left'), findsOneWidget);

    await tester.tap(find.text('Another'));
    expect(opened, ['Chapter 2']);
    await unmountAndClose(tester, isar);
  });
}
