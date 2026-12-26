import 'dart:convert';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/proto/BackupAnime.pb.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/proto/BackupAniyomi.pb.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/proto/BackupCategory.pb.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/proto/BackupMihon.pb.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/proto/BackupSource.pb.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/local_books/local_folders.dart'
    show storedLocalFolders;
import 'package:mangayomi/services/local_books/local_sync.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:path/path.dart' as p;
import 'package:protobuf/protobuf.dart';

enum BackupType { unknown, mangayomi, mihon, aniyomi, kotatsu, neko }

BackupType checkBackupType(String path, Archive archive) {
  final name = p.basename(path);
  if ((archive.files.firstOrNull?.name ?? "").endsWith(".backup.db")) {
    return BackupType.mangayomi;
  } else if ({for (final file in archive.files) file.name}
      .containsAll(const {'categories', 'favourites'})) {
    return BackupType.kotatsu;
  } else if (name.toLowerCase().endsWith(".tachibk") ||
      name.toLowerCase().endsWith(".proto.gz")) {
    return name.contains("xyz.jmir.tachiyomi.mi") || name.contains("aniyomi.mi")
        ? BackupType.aniyomi
        : name.contains("tachiyomi") ||
              name.contains("mihon") ||
              name.contains("komikku")
        ? BackupType.mihon
        : name.contains("neko")
        ? BackupType.neko
        : BackupType.aniyomi;
  }
  return BackupType.unknown;
}

BackupType peekBackupType(String path) {
  final inputStream = InputFileStream(path);
  try {
    final archive = ZipDecoder().decodeStream(inputStream);
    return checkBackupType(path, archive);
  } finally {
    inputStream.closeSync();
  }
}

bool isBackupFile(String path) {
  final name = p.basename(path).toLowerCase();
  if (const ['.backup', '.tachibk', '.proto.gz'].any(name.endsWith)) {
    return true;
  }
  if (!name.endsWith('.zip') && !name.endsWith('.bk')) return false;
  try {
    return peekBackupType(path) != BackupType.unknown;
  } catch (_) {
    return false;
  }
}

class TachiBkImportPreview {
  TachiBkImportPreview({
    required this.conflictingCategories,
    required this.unmatchedSourceNames,
    required this.newSeriesCount,
    required this.updatedSeriesCount,
    required this.newChapterCount,
    this.kinds = const {},
    this.titlesByType = const {},
    this.localBooks = 0,
    this.missingLocalFolders = const [],
  });

  final List<String> conflictingCategories;

  final Map<String, ItemType> unmatchedSourceNames;

  final int newSeriesCount;
  final int updatedSeriesCount;
  final int newChapterCount;

  final Set<ItemType> kinds;

  final Map<ItemType, int> titlesByType;

  final int localBooks;
  final List<String> missingLocalFolders;
}

typedef TachiBkAnime = ({
  List<BackupAnime> entries,
  List<BackupCategory> categories,
  List<BackupSource> sources,
});

Future<({BackupMihon backup, TachiBkAnime? anime})> readTachiBkBackup(
  String path,
  BackupType type,
) async {
  final content = await Isolate.run(() {
    final inputStream = InputFileStream(path);
    try {
      return GZipDecoder().decodeBytes(inputStream.toUint8List());
    } finally {
      inputStream.closeSync();
    }
  });
  final backup = BackupMihon.create()
    ..mergeFromCodedBufferReader(
      CodedBufferReader(content, sizeLimit: 250 << 20),
    );
  if (type != BackupType.aniyomi) return (backup: backup, anime: null);
  final anime = BackupAniyomi.fromBuffer(content);
  List<T> either<T>(List<T> now, List<T> before) =>
      now.isNotEmpty ? now : before;
  return (
    backup: backup,
    anime: (
      entries: either(anime.backupAnime, anime.legacyBackupAnime),
      categories: either(
        anime.backupAnimeCategories,
        anime.legacyBackupAnimeCategories,
      ),
      sources: either(anime.backupAnimeSources, anime.legacyBackupAnimeSources),
    ),
  );
}

Future<TachiBkImportPreview?> previewTachiBkImport(
  String path, {
  Map<String, int> sourceDecisions = const {},
}) async {
  final backupType = peekBackupType(path);
  if (backupType != BackupType.mihon &&
      backupType != BackupType.aniyomi &&
      backupType != BackupType.neko) {
    return null;
  }
  final (:backup, :anime) = await readTachiBkBackup(path, backupType);

  final existingCategoryNames = categoryRepository
      .getAll()
      .map((c) => c.name)
      .whereType<String>()
      .toSet();
  final categoryNames = <String>{for (var c in backup.backupCategories) c.name};

  final installedSourceNames = sourceRepository
      .getAll()
      .where((s) => s.isAdded ?? false)
      .map((s) => (s.itemType, s.name?.toLowerCase()))
      .toSet();
  final unmatchedSources = <String, ItemType>{};

  int newSeries = 0, updatedSeries = 0, newChapters = 0;
  final byType = <ItemType, int>{};
  final kinds = <ItemType>{};
  void count(
    ItemType itemType,
    Iterable<BackupSource> sources,
    MihonTitles titles,
    Iterable<(int, String, List<String>, bool)> entries,
  ) {
    if (entries.isNotEmpty) kinds.add(itemType);
    byType[itemType] = entries.where((entry) => entry.$4).length;
    for (final (sourceId, url, chapterUrls, inLibrary) in entries) {
      final name =
          sources
              .firstWhereOrNull((s) => protoInt(s.sourceId) == sourceId)
              ?.name ??
          "Unknown";
      if (!installedSourceNames.contains((itemType, name.toLowerCase()))) {
        unmatchedSources[name] = itemType;
      }
      if (!inLibrary) continue;
      final existing = titles.find(sourceId, url, chapterUrls);
      if (existing != null) {
        updatedSeries++;
        final existingUrls = chapterRepository
            .getAllByMangaId(existing.id)
            .map((c) => c.url)
            .whereType<String>()
            .toSet();
        newChapters += chapterUrls
            .where((u) => !existingUrls.contains(u))
            .length;
      } else {
        newSeries++;
        newChapters += chapterUrls.length;
      }
    }
  }

  count(
    ItemType.manga,
    backup.backupSources,
    MihonTitles(
      ItemType.manga,
      backup.backupSources,
      sourceDecisions: sourceDecisions,
      neko: backupType == BackupType.neko,
    ),
    [
      for (final m in backup.backupManga)
        (
          protoInt(m.source),
          m.url,
          [for (final c in m.chapters) c.url],
          !m.hasFavorite() || m.favorite,
        ),
    ],
  );

  if (anime != null) {
    categoryNames.addAll(anime.categories.map((c) => c.name));
    count(
      ItemType.anime,
      anime.sources,
      MihonTitles(
        ItemType.anime,
        anime.sources,
        sourceDecisions: sourceDecisions,
      ),
      [
        for (final a in anime.entries)
          (
            protoInt(a.source),
            a.url,
            [for (final e in a.episodes) e.url],
            !a.hasFavorite() || a.favorite,
          ),
      ],
    );
  }

  return TachiBkImportPreview(
    conflictingCategories: categoryNames
        .where(existingCategoryNames.contains)
        .toList(),
    unmatchedSourceNames: unmatchedSources,
    newSeriesCount: newSeries,
    updatedSeriesCount: updatedSeries,
    newChapterCount: newChapters,
    kinds: kinds,
    titlesByType: byType,
  );
}

List<Source> installedSourcesFor(ItemType itemType) => sourceRepository
    .getAll()
    .where((s) => s.itemType == itemType && (s.isAdded ?? false))
    .toList();

/// Mihon hashes a source id from its name, language and version
String? mihonSourceLang(String name, int id) {
  const spelled = {'pt-BR': 'pt-br', 'zh-Hans': 'zh', 'zh-Hant': 'zh-tw'};
  for (final code in {...spelled.keys, ...languagesMap.values}) {
    for (var version = 1; version <= 3; version++) {
      final digest = md5.convert(
        utf8.encode('${name.toLowerCase()}/$code/$version'),
      );
      final hash = digest.bytes.take(8).fold(0, (v, byte) => v << 8 | byte);
      if (hash & 0x7fffffffffffffff == id) return spelled[code] ?? code;
    }
  }
  return null;
}

T? _inLanguage<T>(
  Iterable<T> named,
  String? wanted,
  String? Function(T) languageOf,
) =>
    named.firstWhereOrNull((e) => languageOf(e)?.toLowerCase() == wanted) ??
    named.firstWhereOrNull(
      (e) =>
          wanted == null ||
          wanted == 'all' ||
          const [null, '', 'all'].contains(languageOf(e)),
    );

Source? decidedSource(Manga manga, Map<String, int> decisions) {
  final id = decisions[manga.source ?? 'Unknown'];
  return id == null ? null : sourceRepository.getById(id);
}

Source? sourceHereOf(
  Manga manga,
  Map<String, int> decisions,
  Iterable<Source> installed,
) =>
    decidedSource(manga, decisions) ??
    _inLanguage(
      installed.where(
        (s) => s.name?.toLowerCase() == manga.source?.toLowerCase(),
      ),
      manga.lang?.toLowerCase(),
      (s) => s.lang,
    );

typedef MihonSource = ({String name, Source? installed, String? lang});

class MihonTitles {
  MihonTitles(
    this.itemType,
    Iterable<BackupSource> sources, {
    this.sourceDecisions = const {},
    this.neko = false,
  }) : _names = {for (final s in sources) protoInt(s.sourceId): s.name};

  final ItemType itemType;

  final Map<String, int> sourceDecisions;

  final bool neko;

  final Map<int, String> _names;
  final _sources = <int, MihonSource>{};
  late final _installed = installedSourcesFor(itemType);
  late final _byLink = mangaRepository
      .getByItemType(itemType)
      .where((m) => m.link != null)
      .groupListsBy((m) => m.link!);

  MihonSource sourceOf(int id) => _sources[id] ??= _resolve(id);

  MihonSource _resolve(int id) {
    final name = _names[id] ?? 'Unknown';
    final lang = mihonSourceLang(name, id);
    final picked = sourceDecisions[name];
    final installed = picked != null
        ? sourceRepository.getById(picked)
        : _inLanguage(
            _installed.where(
              (s) => s.name?.toLowerCase() == name.toLowerCase(),
            ),
            lang,
            (s) => s.lang,
          );
    return (
      name: installed?.name ?? (neko ? 'MangaDex' : name),
      installed: installed,
      lang: installed?.lang ?? lang,
    );
  }

  Manga? find(int id, String url, Iterable<String> chapterUrls) {
    final source = sourceOf(id);
    final names = {source.name.toLowerCase(), _names[id]?.toLowerCase()};
    final named = (_byLink[url] ?? const <Manga>[]).where(
      (m) => names.contains(m.source?.toLowerCase()),
    );
    final urls = chapterUrls.toSet();
    return _inLanguage(named, source.lang?.toLowerCase(), (m) => m.lang) ??
        named.firstWhereOrNull(
          (m) =>
              _languageUnsure(m) &&
              chapterRepository
                  .getAllByMangaId(m.id)
                  .any((c) => urls.contains(c.url)),
        );
  }

  void placeLanguage(Manga manga, int id) {
    if (_languageUnsure(manga)) manga.lang = sourceOf(id).lang ?? manga.lang;
  }

  /// Titles of unknown language were saved as 'en'
  bool _languageUnsure(Manga m) => m.lang == 'en' && m.sourceId == null;
}

String? mangaIdentity(Manga m, [Source? source]) => (m.link ?? '').isEmpty
    ? null
    : '${m.itemType.index}|${source?.name ?? m.source}|'
          '${source?.lang ?? m.lang}|${m.link}';

class ExistingMangaIndex {
  ExistingMangaIndex() : this.of(mangaRepository.getAll());

  ExistingMangaIndex.of(Iterable<Manga> rows) {
    for (final m in rows) {
      if (isLocalTitle(m)) {
        _local.putIfAbsent(m.itemType, () => {})[m.link ?? ''] = m;
      } else if (mangaIdentity(m) case final key?) {
        _byKey[key] = m;
      }
    }
  }

  final _byKey = <String, Manga>{};
  final _local = <ItemType, Map<String, Manga>>{};

  Manga? find(Manga incoming, [Source? source]) {
    if (!isLocalTitle(incoming)) {
      return _byKey[mangaIdentity(incoming)] ??
          _byKey[mangaIdentity(incoming, source)];
    }
    final rows = _local[incoming.itemType];
    if (rows == null) return null;
    return rows[matchLocalTitle(incoming.link ?? '', rows.keys)];
  }
}

TachiBkImportPreview previewMangayomiBackup(
  Map<String, dynamic> backup, {
  Map<String, int> sourceDecisions = const {},
}) {
  final mangaList = backupManga(backup);
  final chapterList = backupChapters(backup);
  final categoryList = backupCategories(backup);

  final existingCategoryNames = categoryRepository
      .getAll()
      .map((c) => c.name)
      .whereType<String>()
      .toSet();
  final categoryNames = <String>{
    for (final c in categoryList ?? <Category>[])
      if (c.name != null) c.name!,
  };

  final installedSourceNames = sourceRepository
      .getAll()
      .where((s) => s.isAdded ?? false)
      .map((s) => (s.itemType, s.name?.toLowerCase()))
      .toSet();
  final unmatchedSources = <String, ItemType>{};

  final existingManga = ExistingMangaIndex();
  final chaptersByMangaId = <int, List<Chapter>>{};
  for (final c in chapterList ?? <Chapter>[]) {
    if (c.mangaId == null) continue;
    chaptersByMangaId.putIfAbsent(c.mangaId!, () => []).add(c);
  }

  int newSeries = 0, updatedSeries = 0, newChapters = 0;
  final byType = <ItemType, int>{};
  final kinds = <ItemType>{};
  final localLinks = <String>[];
  for (final m in mangaList ?? <Manga>[]) {
    final srcName = m.source ?? "Unknown";
    if (m.isLocalArchive != true &&
        !installedSourceNames.contains((m.itemType, srcName.toLowerCase()))) {
      unmatchedSources[srcName] = m.itemType;
    }
    kinds.add(m.itemType);
    if (isLocalTitle(m)) localLinks.add(m.link ?? '');
    if (!(m.favorite ?? false)) continue;
    byType.update(m.itemType, (n) => n + 1, ifAbsent: () => 1);
    final existing = existingManga.find(m, decidedSource(m, sourceDecisions));
    final mangaChapters = m.id != null
        ? chaptersByMangaId[m.id!] ?? const <Chapter>[]
        : const <Chapter>[];
    if (existing != null) {
      updatedSeries++;
      final existingUrls = chapterRepository
          .getAllByMangaId(existing.id)
          .map((c) => c.url)
          .whereType<String>()
          .toSet();
      newChapters += mangaChapters
          .where((c) => c.url != null && !existingUrls.contains(c.url))
          .length;
    } else {
      newSeries++;
      newChapters += mangaChapters.length;
    }
  }

  final local = summarizeLocalBooks(localLinks, {
    'local',
    for (final f in storedLocalFolders(settingsRepository.current))
      f.name ?? '',
  });
  return TachiBkImportPreview(
    conflictingCategories: categoryNames
        .where(existingCategoryNames.contains)
        .toList(),
    unmatchedSourceNames: unmatchedSources,
    newSeriesCount: newSeries,
    updatedSeriesCount: updatedSeries,
    newChapterCount: newChapters,
    kinds: kinds,
    titlesByType: byType,
    localBooks: local.books,
    missingLocalFolders: local.missingFolders,
  );
}

List<Manga>? backupManga(Map<String, dynamic> backup) =>
    (backup["manga"] as List?)
        ?.map((e) => Manga.fromJson(e)..itemType = convertToItemType(e))
        .toList();

List<Chapter>? backupChapters(Map<String, dynamic> backup) =>
    (backup["chapters"] as List?)?.map((e) => Chapter.fromJson(e)).toList();

List<Category>? backupCategories(Map<String, dynamic> backup) =>
    (backup["categories"] as List?)
        ?.map(
          (e) =>
              Category.fromJson(e)..forItemType = convertToItemTypeCategory(e),
        )
        .toList();

ItemType convertToItemType(Map<String, dynamic> backup) {
  final isManga = backup['isManga'];
  return isManga == null
      ? ItemType.values[backup['itemType'] ?? 0]
      : isManga
      ? ItemType.manga
      : ItemType.anime;
}

ItemType convertToItemTypeCategory(Map<String, dynamic> backup) {
  final forManga = backup['forManga'];
  return forManga == null
      ? ItemType.values[backup['forItemType'] ?? 0]
      : forManga
      ? ItemType.manga
      : ItemType.anime;
}

int protoInt(Object value) {
  if (value is int) {
    return value;
  }
  return (value as dynamic).toInt() as int;
}

/// Mihon stores seconds, some forks milliseconds
int changedAtMillis(Object value) {
  final at = protoInt(value);
  return at < 100000000000 ? at * 1000 : at;
}
