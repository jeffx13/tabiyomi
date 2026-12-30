import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/book_reader/book_keeper.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/modules/reader_common/widgets/read_next_row.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:shiori/shiori.dart';

class BookEnding {
  BookEnding(this.book, this.keeper, this.context, this.ref);

  final OpenBook book;
  final BookKeeper keeper;
  final BuildContext context;
  final WidgetRef ref;

  bool _showing = false;

  Future<void>? _asked;

  Future<void> askForNewer() => _asked ??= () async {
    try {
      await ref.read(
        updateMangaDetailProvider(
          mangaId: book.manga.id,
          isInit: false,
          showToast: false,
        ).future,
      );
    } catch (e) {
      AppLogger.log('book reader: newer: $e', logLevel: LogLevel.warning);
      _asked = null;
    }
  }();

  void show() {
    if (keeper.visit == null) keeper.finishBook();
    if (!context.mounted || _showing) return;
    _showing = true;
    AfterBook after() {
      final last = book.rows.last;
      final now = mangaRepository.findById(book.manga.id!) ?? book.manga;
      final next = book.web
          ? ChapterControllerMixin.neighboursIn(now, last).next
          : _nextBookAfter(book.rows, book.opened, now.id);
      return (next: next, heldBack: next == null && now.holdsBackAfter(last));
    }

    final follows = after();
    unawaited(
      showBookEnd(
        context,
        title: book.manga,
        follows: follows,
        coming: book.web && follows.next == null
            ? askForNewer().then((_) => after())
            : null,
        onNext: (next) {
          ReaderChapterNavigation.markNavigatingToChapter();
          unawaited(
            pushReplacementMangaReaderView(context: context, chapter: next),
          );
        },
      ).whenComplete(() => _showing = false),
    );
  }
}

Chapter? _nextBookAfter(List<Chapter> rows, Chapter opened, int? mangaId) {
  final end = rows
      .map((r) => r.number ?? 0)
      .fold<double>(0, (a, b) => b > a ? b : a);
  return chapterRepository
      .getAllByMangaId(mangaId)
      .where(
        (c) => c.archivePath != opened.archivePath && (c.number ?? 0) > end,
      )
      .sorted((a, b) => (a.number ?? 0).compareTo(b.number ?? 0))
      .firstOrNull;
}

typedef AfterBook = ({Chapter? next, bool heldBack});

Future<void> showBookEnd(
  BuildContext context, {
  required Manga title,
  required AfterBook follows,
  Future<AfterBook>? coming,
  required void Function(Chapter next) onNext,
}) => showShioriSheet<void>(
  context,
  scrollable: false,
  useRootNavigator: false,
  builder: (sheet) => FutureBuilder(
    future: coming,
    initialData: follows,
    builder: (sheet, found) {
      final (:next, :heldBack) = found.data ?? follows;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Symbols.auto_stories_rounded, size: 40),
              const SizedBox(height: 12),
              Text(
                heldBack
                    ? sheet.l10n.no_more_downloaded
                    : sheet.l10n.book_finished,
                textAlign: TextAlign.center,
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              if (heldBack)
                Text(
                  sheet.l10n.mode_is_on(sheet.l10n.downloaded_only),
                  textAlign: TextAlign.center,
                  style: sheet.shiori.caption,
                ),
              const SizedBox(height: 20),
              if (next != null)
                FilledButton.icon(
                  icon: const Icon(Symbols.arrow_forward_rounded),
                  label: Text(sheet.l10n.book_next(next.name ?? '')),
                  onPressed: () {
                    Navigator.pop(sheet);
                    onNext(next);
                  },
                )
              else ...[
                ShioriButton.secondary(
                  label: sheet.l10n.close,
                  onPressed: () => Navigator.pop(sheet),
                ),
                ReadNextRow(
                  after: title,
                  onOpen: (chapter) {
                    Navigator.pop(sheet);
                    onNext(chapter);
                  },
                  frame: (row) => Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: row,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  ),
);
