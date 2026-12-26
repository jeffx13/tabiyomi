import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/releases/airing_store.dart';
import 'package:mangayomi/services/releases/awaited_release.dart';
import 'package:mangayomi/services/releases/bangumi_store.dart';
import 'package:mangayomi/services/releases/title_outlook.dart';
import 'package:mangayomi/utils/frame_gaps.dart';

Future<void> askForDays(List<Manga> titles) async {
  await airingStore.load();
  await bangumiStore.load();
  final coming = <(Manga, int)>[];
  final again = <Manga>[];
  final gaps = FrameGaps();
  for (final manga in titles) {
    final outlook = outlookOfTitle(manga, web: true);
    if (!outlook.over || awaitedRelease(manga, web: true) != null) {
      coming.add((manga, outlook.history.days.lastOrNull ?? 0));
    } else if (!manga.getsNothingMore &&
        (bangumiStore.peek(manga)?.isNotEmpty ?? false)) {
      again.add(manga);
    }
    await gaps.leave();
  }
  coming.sort((a, b) => b.$2.compareTo(a.$2));
  final asked = [for (final (manga, _) in coming) manga];
  await airingStore.refresh(asked);
  await bangumiStore.refresh([...asked, ...again]);
}
