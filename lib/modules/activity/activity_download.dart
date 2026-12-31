import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';

void downloadFromSources(BuildContext context, List<Chapter> chapters) {
  final titles = mangaRepository
      .getAllByIds({for (final c in chapters) c.mangaId!}.toList())
      .nonNulls
      .toList();
  final asked = {
    for (final manga in titles)
      if (sourceRepository.hasSourceOf(manga)) manga.id,
  };
  final queue = [
    for (final c in chapters)
      if (asked.contains(c.mangaId)) c,
  ];
  final source = titles
      .firstWhereOrNull(
        (manga) =>
            !asked.contains(manga.id) && !(manga.isLocalArchive ?? false),
      )
      ?.source;
  if (queue.isEmpty && source != null) {
    botToast(context.l10n.source_not_installed_named(source));
    return;
  }
  queueDownloads(
    ProviderScope.containerOf(context, listen: false),
    queue,
    note: source == null
        ? null
        : (l10n) => l10n.source_not_installed_named(source),
  );
}
