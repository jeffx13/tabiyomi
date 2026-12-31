import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/sync/pulled_places.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/local_sync.dart';
import 'package:mangayomi/services/local_books/open_rules.dart';
import 'package:mangayomi/services/local_books/txt_book.dart';
import 'package:mangayomi/utils/client_id.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';

class PulledChapters {
  PulledChapters({required this.takeIds, required this.places});

  final PulledPlaces places;

  final bool takeIds;

  final _listed = <int, List<LocalChapterRow>>{};

  Chapter? named(Manga manga, String? name) {
    final id = _chaptersOf(manga).where((c) => c.name == name).firstOrNull?.id;
    return id == null ? null : chapterRepository.findByIdSync(id);
  }

  List<LocalChapterRow> _chaptersOf(Manga manga) => _listed[manga.id!] ??= [
    for (final c in chapterRepository.getAllByMangaId(manga.id)) _row(c),
  ];

  static String _underTitle(Manga title, String path) {
    final link = title.link ?? '';
    if (title.isLocalArchive != true ||
        isOutsideFolders(link) ||
        isOutsideFolders(path)) {
      return path;
    }
    final file = path.replaceAll(r'\', '/');
    final (inside, of) = (relativeKey(file), relativeKey(link));
    return of.isNotEmpty && (inside == of || inside.startsWith('$of/'))
        ? rebaseFolder(file, folderOf(file), folderOf(link))
        : path;
  }

  bool _isTaken(Manga manga, String path, String url) => _chaptersOf(manga).any(
    (r) =>
        r.url == url &&
        r.path.isNotEmpty &&
        mayBeOneFile(r.path, path) &&
        chapterRepository.findByIdSync(r.id)?.fileStamp != null,
  );

  static LocalChapterRow _row(Chapter c) => (
    id: c.id!,
    path: c.archivePath ?? '',
    url: c.url ?? '',
    name: c.name ?? '',
  );

  bool apply(Map<String, dynamic> wire) {
    final incoming = wire['updatedAt'] as int;
    final clientId = wire['clientId'] as int;
    final mangaLocal = mangaRepository.getByClientId(
      wire['mangaClientId'] as int,
    );
    if (mangaLocal == null) return false;

    var url = wire['url'] as String? ?? '';
    final archivePath = wire['archivePath'] as String? ?? '';
    final holder = chapterRepository.getByClientId(clientId);
    final taken =
        holder != null && !mayBeOneFile(holder.archivePath ?? '', archivePath);
    var existing = taken ? null : holder;
    final name = wire['name'] as String? ?? '';
    if (existing == null) {
      final rows = _chaptersOf(mangaLocal);
      final id = mangaLocal.isLocalArchive == true
          // Volumes repeat section ids, match on file path and section
          ? matchLocalChapter(rows, path: archivePath, url: url, name: name)
          : url.isNotEmpty
          ? rows.where((r) => r.url == url).firstOrNull?.id
          : matchLocalChapter(rows, path: '', url: '', name: name);
      if (id != null) existing = chapterRepository.findByIdSync(id);
    }
    // Text section ids shift between file versions, keep local count
    if (existing != null &&
        isTxtPath(existing.archivePath) &&
        existing.fileStamp != null &&
        existing.name == name) {
      final from = txtSectionNumber(url), to = txtSectionNumber(existing.url);
      if (from != null && to != null && from != to) {
        url = existing.url!;
        wire = {
          ...wire,
          'url': url,
          for (final field in ['position', 'annotations'])
            if (wire.containsKey(field))
              field: shiftTxtPlaces(wire[field] as String?, to - from),
        };
      }
    }
    // A missing field (old host, long list) must not clear highlights
    final hasNotes = wire.containsKey('annotations');
    final remoteNotes = wire['annotations'] as String?;
    final theirsUntouched = isChapterUntouched(
      isRead: wire['isRead'] as bool?,
      isBookmarked: wire['isBookmarked'] as bool?,
      lastPageRead: wire['lastPageRead'] as String?,
      position: wire['position'] as String?,
      annotations: remoteNotes,
    );
    final oursUntouched =
        existing == null ||
        isChapterUntouched(
          isRead: existing.isRead,
          isBookmarked: existing.isBookmarked,
          lastPageRead: existing.lastPageRead,
          // Ignore fields the row lacks, or it bounces between devices forever
          position: wire.containsKey('position') ? existing.position : null,
          annotations: hasNotes ? existing.annotations : null,
        );
    final now = DateTime.now().millisecondsSinceEpoch;
    final duration = (wire['duration'] as int?)?.toString();
    if (existing != null && (existing.updatedAt ?? 0) >= incoming) {
      final merged = mergeAnnotations(existing.annotations, remoteNotes);
      final takesMarks = oursUntouched && !theirsUntouched;
      final changed = takesMarks || !identical(merged, existing.annotations);
      final takesId = takeIds && !taken && existing.clientId != clientId;
      if (!changed && !takesId) return true;
      if (takesMarks) {
        existing
          ..isRead = wire['isRead'] as bool? ?? false
          ..isBookmarked = wire['isBookmarked'] as bool? ?? false
          ..lastPageRead = wire['lastPageRead'] as String? ?? ''
          ..position = wire['position'] as String?
          ..duration = (existing.duration ?? '').isEmpty
              ? duration
              : existing.duration;
      }
      if (takesId) existing.clientId = clientId;
      if (changed) {
        existing
          ..annotations = merged
          ..updatedAt = now;
      }
      chapterRepository.putSync(existing);
      return true;
    }

    if (existing == null &&
        isTxtPath(archivePath) &&
        _isTaken(mangaLocal, archivePath, url)) {
      return true;
    }

    final keepsMarks = theirsUntouched && !oursUntouched;
    final was = existing == null ? null : _row(existing);
    final placeWas = (existing?.lastPageRead, existing?.position);
    final chapter =
        existing ??
        Chapter(mangaId: mangaLocal.id, name: wire['name'] as String?);
    final position = wire.containsKey('position')
        ? wire['position'] as String?
        : chapter.position;
    final annotations = hasNotes
        ? mergeAnnotations(remoteNotes, chapter.annotations)
        : chapter.annotations;
    // Downloads are found by chapter name, don't rename downloaded ones
    final keepsName =
        existing != null && downloadRepository.getById(existing.id!) != null;
    if (chapter.mangaId != mangaLocal.id) {
      chapter
        ..place = null
        ..unlistedSince = null
        ..isUnlisted = null;
    }
    chapter
      ..clientId = taken ? chapter.clientId ?? generateClientId() : clientId
      ..mangaId = mangaLocal.id
      ..name = keepsName ? chapter.name : wire['name'] as String?
      ..archivePath = (chapter.archivePath ?? '').isEmpty
          ? _underTitle(mangaLocal, archivePath)
          : chapter.archivePath
      ..url = wire['url'] as String? ?? ''
      ..scanlator = keepsName
          ? chapter.scanlator
          : wire['scanlator'] as String? ?? ''
      ..dateUpload = (wire['dateUpload'] as int?)?.toString() ?? ''
      ..isFiller = wire['isFiller'] as bool? ?? false
      ..thumbnailUrl = wire['thumbnailUrl'] as String?
      ..description = wire['description'] as String?
      ..downloadSize = (wire['downloadSize'] as int?)?.toString()
      ..duration = duration ?? (keepsMarks ? chapter.duration : null)
      ..annotations = annotations
      ..number = wire.containsKey('number')
          ? (wire['number'] as num?)?.toDouble()
          : chapter.number
      ..isExtra = wire['isExtra'] as bool? ?? chapter.isExtra ?? false
      ..manga.value = mangaLocal
      ..updatedAt =
          !keepsMarks && (!hasNotes || identical(annotations, remoteNotes))
          ? incoming
          : now;
    if (!keepsMarks) {
      chapter
        ..isRead = wire['isRead'] as bool? ?? false
        ..isBookmarked = wire['isBookmarked'] as bool? ?? false
        ..lastPageRead = wire['lastPageRead'] as String? ?? ''
        ..position = position;
    }
    chapterRepository.putSync(chapter);
    chapter.manga.saveSync();
    if (existing != null &&
        (chapter.lastPageRead, chapter.position) != placeWas) {
      places.moved(
        PulledPlace(
          mangaId: mangaLocal.id!,
          chapterId: chapter.id!,
          current: false,
          device: wire['readOn'] as String?,
          lastPageRead: chapter.lastPageRead,
          position: chapter.position,
          isRead: chapter.isRead ?? false,
        ),
      );
    }
    final row = _row(chapter);
    if (row != was) {
      final rows = _listed[mangaLocal.id!];
      if (was != null) rows?.remove(was);
      rows?.add(row);
    }
    return true;
  }
}
