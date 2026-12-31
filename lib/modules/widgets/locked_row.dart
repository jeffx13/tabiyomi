import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

extension LockedChapters on WidgetRef {
  ChapterLock? watchLockOf(Chapter chapter) {
    if (chapter.locked == null) return null;
    watch(
      downloadedChapterIdsProvider.select(
        (ids) => ids.value?.contains(chapter.id),
      ),
    );
    return lockOf(chapter);
  }

  void watchLocks(Manga manga) {
    if (manga.chapters.any((c) => c.locked != null)) {
      watch(downloadedChapterIdsProvider);
    }
  }
}

class LockedFaint extends StatelessWidget {
  const LockedFaint({super.key, required this.locked, required this.child});

  final bool locked;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      locked ? Opacity(opacity: 0.5, child: child) : child;
}

class LockMark extends StatelessWidget {
  const LockMark({super.key, this.box = 40});

  final double box;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: box,
    child: Icon(
      Symbols.lock_rounded,
      fill: 1,
      size: context.shiori.scaled(20),
      color: context.shiori.color.fgMuted,
    ),
  );
}
