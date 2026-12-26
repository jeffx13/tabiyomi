import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/modules/reader_common/widgets/chapter_bar_title.dart';
import 'package:mangayomi/providers/show_info_provider.dart';
import 'package:mangayomi/services/episode_match.dart';

import '../../support/test_app.dart';
import '../../support/titles.dart';

class _ByNumber extends ChapterNumberDisplay {
  @override
  Set<int> build() => {7};
}

void main() {
  Future<void> pump(WidgetTester tester, Chapter? chapter) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        chapterNumberDisplayProvider.overrideWith(_ByNumber.new),
        episodeMatchProvider(7).overrideWithValue(null),
        episodeMatchProvider(8).overrideWithValue((
          byChapter: {
            1: (
              web: const WebEpisode(number: 3, titles: {'en': 'Killing Magic'}),
              number: 3,
            ),
          },
          offset: 0,
        )),
      ],
      child: testApp(
        Scaffold(
          appBar: AppBar(title: ChapterBarTitle(chapter: chapter)),
        ),
        theme: testTheme(brightness: Brightness.dark),
      ),
    ),
  );

  testWidgets('names the series, and the episode as its list does', (
    tester,
  ) async {
    final manga = testManga(
      id: 7,
      name: 'Frieren',
      itemType: ItemType.anime,
      source: 'test',
      link: '',
      imageUrl: '',
      favorite: false,
    );
    final episode = Chapter(
      mangaId: 7,
      name: 'Frieren Episode 3 - Killing magic',
    );
    episode.manga.value = manga;

    await pump(tester, episode);
    expect(find.text('Frieren'), findsOneWidget);
    expect(find.text('Episode 3'), findsOneWidget);
  });

  testWidgets('an episode its source only numbers has the web'
      's title', (tester) async {
    final manga = testManga(
      id: 8,
      name: 'Frieren',
      itemType: ItemType.anime,
      source: 'test',
      link: '',
      imageUrl: '',
      favorite: false,
    );
    final episode = Chapter(id: 1, mangaId: 8, name: 'Episode 3');
    episode.manga.value = manga;

    await pump(tester, episode);
    expect(find.text('3. Killing Magic'), findsOneWidget);
  });

  testWidgets('says nothing of a chapter it does not know', (tester) async {
    await pump(tester, null);
    expect(find.byType(Text), findsNothing);
  });
}
