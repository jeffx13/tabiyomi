import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/after_undo.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';

void tellTrackers(ProviderContainer container, List<Chapter> read) {
  final ids = [for (final chapter in read) chapter.id!];
  for (final chapter in chapterRepository.getAllByIds(ids)) {
    if (chapter?.isRead ?? false) chapter!.updateTrackChapterRead(container);
  }
}

void Function() tellTrackersAfterUndo(
  ProviderContainer container,
  List<Chapter> read,
) => afterUndo(() => tellTrackers(container, read));
