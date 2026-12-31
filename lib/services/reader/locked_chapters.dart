import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/repositories/download_repository.dart';

ChapterLock? lockOf(Chapter chapter) =>
    chapter.locked == null ||
        downloadRepository.getByChapterId(chapter.id)?.isDownload == true
    ? null
    : chapter.locked;
