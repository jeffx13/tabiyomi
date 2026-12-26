import 'dart:async';

import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/services/trackers/source_links.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/tracker_ids.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/listed_chapters.dart';
import 'package:mangayomi/services/releases/awaited_release.dart';
import 'package:mangayomi/services/releases/release_outlook.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/source_failure.dart';
part 'update_manga_detail_providers.g.dart';

@riverpod
Future<dynamic> updateMangaDetail(
  Ref ref, {
  required int? mangaId,
  required bool isInit,
  bool showToast = true,
}) async {
  // Read before awaiting, the provider may be disposed by then
  final updateErrors = ref.read(updateErrorsProvider.notifier);
  final container = ref.container;
  try {
    final manga = mangaRepository.findById(mangaId!);
    if (manga == null) return;

    if ((manga.isLocalArchive ?? false) ||
        (isInit &&
            !manga.neverLoaded &&
            chapterRepository.countByMangaId(mangaId) > 0)) {
      return;
    }
    final source = getSource(
      manga.lang!,
      manga.source!,
      manga.sourceId,
      installedOnly: true,
    );
    if (source == null) return;
    final asked = _placeOf(manga);
    final detail = await ref.read(
      getDetailProvider(url: manga.link!, source: source).future,
    );
    final listed = detail.chapters ?? const <MChapter>[];
    if (listed.isEmpty && chapterRepository.countByMangaId(mangaId) > 0) {
      throw SourceFailure(
        localizedMessage(
          manga.itemType == ItemType.anime
              ? (l10n) => l10n.source_lists_no_episodes
              : (l10n) => l10n.source_lists_no_chapters,
        ),
        SourceProblem.empty,
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch;

    Manga? refreshed;
    final aliases = <int, Chapter>{};
    final dropped = <int, int?>{};
    void announce() => chapterRepository.afterConsolidation(aliases, dropped);
    await mangaRepository.writeTransactionAsync(() async {
      final current = await mangaRepository.findByIdAsync(mangaId);
      if (current == null || _placeOf(current) != asked) return;
      final neverLoaded = current.neverLoaded;
      final original = await chapterRepository.getAllByMangaIds([mangaId]);
      final consolidated = await chapterRepository.consolidateDuplicatesAsync(
        original,
        mangaName: current.name ?? '',
        now: now,
        isScheduled: isDownloadScheduled,
        resolveDirectories: downloadDirectories,
      );
      aliases.addAll(consolidated.canonicalById);
      dropped.addAll(consolidated.removedClientIds);
      final before = current.link;
      describeTitle(
        current,
        detail,
        source,
        // Renaming would lose downloads, their paths use the name
        rename: consolidated.storageIds.isEmpty,
      );
      if (_pathOf(before) != _pathOf(current.link)) current.updatedAt = now;
      if (listed.isNotEmpty) current.lastUpdate = now;
      await mangaRepository.putAsync(current);
      refreshed = current;

      if (listed.isEmpty) return;
      final chapters = ListedChapters(
        current,
        consolidated,
        now: now,
        firstLoad: neverLoaded || consolidated.chapters.isEmpty,
      );
      dropped.addAll(await chapters.store(listed, original));
    }, afterCommit: announce);
    if (refreshed case final title?) await linkBySourceIds([title]);
    updateErrors.remove(mangaId);
  } catch (e, s) {
    if (!showToast) rethrow;
    if (checkOf(e) case final check?) {
      final again = updateMangaDetailProvider(mangaId: mangaId, isInit: isInit);
      siteChecks.waitFor(check, () {
        container
          ..invalidate(again)
          ..read(again.future).ignore();
      }, who: mangaId);
    } else {
      toastError(e, stack: s, source: 'updateMangaDetail');
    }
  }
}

Object _placeOf(Manga m) => (m.link, m.sourceId, m.source, m.lang, m.itemType);

String? _pathOf(String? link) => Uri.tryParse(link ?? '')?.path;

void describeTitle(
  Manga manga,
  MManga detail,
  Source source, {
  required bool rename,
}) {
  final cover = detail.imageUrl.trimmedOrDefault(manga.imageUrl);
  final genres = {
    for (final genre in detail.genre ?? const []) '$genre'.trim(),
  };
  manga
    ..imageUrl = (cover ?? '').isEmpty || cover!.startsWith('http')
        ? cover
        : cover.startsWith('//')
        ? 'https:$cover'
        : cover.atSite(source.baseUrl)
    ..name = rename ? detail.name.trimmedOrDefault(manga.name) : manga.name
    ..genre = genres.isEmpty ? manga.genre ?? [] : genres.toList()
    ..author = detail.author.trimmedOrDefault(manga.author) ?? ''
    ..artist = detail.artist.trimmedOrDefault(manga.artist) ?? ''
    ..status = detail.status == Status.unknown
        ? manga.status
        : detail.status ?? Status.unknown
    ..description = detail.description.trimmedOrDefault(manga.description) ?? ''
    ..link = detail.link.trimmedOrDefault(manga.link)
    ..itemType = source.itemType
    ..nextUpdate = statedNextUpdate(detail) ?? stillStated(manga.nextUpdate)
    ..trackerIds = withSourceIds(manga.trackerIds, detail.trackerIds);
}

const _loadedAtOnce = 2;
final _added = <int, Completer<void>>{};
var _loaders = 0;

Future<void> loadAddedTitle(ProviderContainer container, int mangaId) {
  final done = (_added[mangaId] ??= Completer<void>()).future;
  if (_loaders < _loadedAtOnce) unawaited(_loadAdded(container));
  return done;
}

Future<void> _loadAdded(ProviderContainer container) async {
  _loaders++;
  while (_added.isNotEmpty) {
    final next = _added.keys.first;
    final done = _added.remove(next)!;
    final provider = updateMangaDetailProvider(
      mangaId: next,
      isInit: true,
      showToast: false,
    );
    final loading = container.listen(provider.future, (_, _) {});
    try {
      await loading.read();
    } catch (error, stack) {
      recordError(
        error,
        stack: stack,
        source: 'updateMangaDetail',
        level: LogLevel.warning,
      );
    } finally {
      loading.close();
      done.complete();
    }
  }
  _loaders--;
}
