import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/title/widgets/chapter_list_head.dart';
import 'package:mangayomi/providers/downloaded_only_state_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  testWidgets('Clear filters ends Downloaded only, but not from a title of '
      "one's own files, which it never narrows", (tester) async {
    await tester.runAsync(openTestDb);
    isar.writeTxnSync(
      () => isar.settings.putSync(Settings()..downloadedOnlyMode = true),
    );
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, found, _) {
            ref = found;
            found.watch(downloadedOnlyStateProvider);
            return const SizedBox();
          },
        ),
      ),
    );
    bool afterClearing(Manga manga) {
      clearChapterFilters(ref, manga);
      return ref.read(downloadedOnlyStateProvider);
    }

    expect(afterClearing(testManga(id: 1, isLocalArchive: true)), isTrue);
    expect(afterClearing(testManga(id: 2)), isFalse);
    await handOverQueue(tester);
    await unmountAndClose(tester, isar);
  });
}
