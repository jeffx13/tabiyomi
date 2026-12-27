import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:mangayomi/repositories/download_repository.dart';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/danmaku.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/danmaku/danmaku_search.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/opened_videos.dart';
import 'package:mangayomi/services/http/source_answers.dart';
import 'package:mangayomi/services/source_workers.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/torrent_server.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:path/path.dart' as p;

import '../models/source.dart';

import 'package:mangayomi/utils/error_toast.dart';
part 'get_video_list.g.dart';

@riverpod
Future<(List<Video>, bool, List<String>, Directory?)> getVideoList(
  Ref ref, {
  required Chapter episode,
}) async {
  (List<Video>, bool, List<String>, Directory?) result;
  final keepAlive = ref.keepAlive();
  try {
    final storageProvider = StorageProvider();
    // Creating this folder needs all-files access on Android
    final useMpvConfig =
        settingsRepository.currentOrNull?.useMpvConfig ?? false;
    final mpvDirectory = useMpvConfig
        ? await storageProvider.getMpvDirectory()
        : null;
    final isLocalArchive =
        episode.manga.value!.isLocalArchive! &&
        episode.manga.value!.source != "torrent";
    final candidateDirectories = await downloadDirectories(episode);
    final downloadedName =
        downloadRepository.getByChapterId(episode.id)?.isDownload == false
        ? null
        : downloadName(episode);
    Directory? downloadedDirectory;
    for (final directory
        in downloadedName == null ? <Directory>[] : candidateDirectories) {
      if (File(p.join(directory.path, '$downloadedName.mp4')).existsSync()) {
        downloadedDirectory = directory;
        break;
      }
    }
    if (!isLocalArchive && downloadedDirectory == null) {
      await episode.forgetLostDownload();
    }
    final archivePath = episode.archivePath ?? '';
    final opened = isOpenedVideo(episode.manga.value);
    final resolvedArchivePath = opened
        ? archivePath
        : isLocalArchive
        ? await bringLocalFile(episode)
        : archivePath.isEmpty
        ? null
        : await resolveLocalArchivePath(archivePath);
    List<String> infoHashes = [];
    if (downloadedDirectory != null || isLocalArchive) {
      final animeDir =
          resolvedArchivePath != null && episode.manga.value?.source == "local"
          ? Directory(p.dirname(resolvedArchivePath))
          : null;
      final path = isLocalArchive
          ? resolvedArchivePath
          : p.join(downloadedDirectory!.path, '$downloadedName.mp4');
      final subtitles = opened
          ? subtitlesBeside(path!)
          : _tracksIn(
              Directory(
                isLocalArchive
                    ? '${(await storageProvider.getMangaChapterDirectory(episode, mangaMainDirectory: animeDir ?? candidateDirectories.first))!.path}_subtitles'
                    : p.join(
                        downloadedDirectory!.path,
                        '${downloadedName}_subtitles',
                      ),
              ),
            );
      final soundDir = isLocalArchive
          ? null
          : Directory(
              p.join(
                downloadedDirectory!.path,
                downloadedSoundFolder(downloadedName!),
              ),
            );
      final audios = soundDir == null ? <Track>[] : _tracksIn(soundDir);
      keepAlive.close();
      return (
        [
          Video(
            path!,
            episode.name!,
            path,
            subtitles: subtitles,
            audios: audios,
          ),
        ],
        true,
        infoHashes,
        mpvDirectory,
      );
    }
    final source = getSource(
      episode.manga.value!.lang!,
      episode.manga.value!.source!,
      episode.manga.value!.sourceId,
      installedOnly: true,
    );
    final proxyServer = ref.read(androidProxyServerStateProvider);

    final isMihonTorrent =
        source?.sourceCodeLanguage == SourceCodeLanguage.mihon &&
        source!.name!.contains("(Torrent");
    if ((source?.isTorrent ?? false) ||
        episode.manga.value!.source == "torrent" ||
        isMihonTorrent) {
      List<Video> list = [];

      List<Video> torrentList = [];
      if (episode.archivePath?.isNotEmpty ?? false) {
        final (videos, infohash) = await MTorrentServer().getTorrentPlaylist(
          episode.url,
          episode.archivePath,
        );
        keepAlive.close();
        final hashes = <String>{};
        if (infohash != null && infohash.isNotEmpty) {
          hashes.add(infohash);
        }
        for (var video in videos) {
          final h = Uri.tryParse(video.url)?.queryParameters['infohash'];
          if (h != null && h.isNotEmpty) {
            hashes.add(h);
          }
        }
        return (videos, false, hashes.toList(), mpvDirectory);
      }

      try {
        list = await sourceWorkers.getVideoList(
          source: source!,
          url: episode.url!,
          proxyServer: proxyServer,
        );
      } catch (e, stackTrace) {
        recordError(e, stack: stackTrace, source: 'get_video_list');
        list = [Video(episode.url!, episode.name!, episode.url!)];
      }

      for (var v in list) {
        final (videos, infohash) = await MTorrentServer().getTorrentPlaylist(
          v.url,
          episode.archivePath,
        );
        if (infohash != null &&
            infohash.isNotEmpty &&
            !infoHashes.contains(infohash)) {
          infoHashes.add(infohash);
        }
        for (var video in videos) {
          torrentList.add(
            video..quality = video.quality.substringBeforeLast("."),
          );
          final videoHash = Uri.tryParse(video.url)
              ?.queryParameters['infohash'];
          if (videoHash != null &&
              videoHash.isNotEmpty &&
              !infoHashes.contains(videoHash)) {
            infoHashes.add(videoHash);
          }
        }
      }
      keepAlive.close();
      return (torrentList, false, infoHashes, mpvDirectory);
    }

    final checks = SiteCheckScope();
    final videos = await checks.run(() async {
      final list = await explainingSourceFailures(
        () => sourceWorkers.getVideoList(
          source: source!,
          url: episode.url!,
          proxyServer: proxyServer,
        ),
        nothing: (videos) => videos.every((video) => video.url.isEmpty),
      );
      final videos = <Video>[];
      final qualityCounts = <String, int>{};
      for (final video in list) {
        if (video.url.isEmpty) continue;
        if (videos.any(
          (element) =>
              element.url == video.url && element.quality == video.quality,
        )) {
          continue;
        }
        final baseQuality = video.quality.isEmpty ? 'Default' : video.quality;
        final count = (qualityCounts[baseQuality] ?? 0) + 1;
        qualityCounts[baseQuality] = count;
        video.quality = count > 1 ? '$baseQuality ($count)' : baseQuality;
        videos.add(video);
      }
      return videos;
    }, hasUsableResult: (videos) => videos.isNotEmpty);

    result = (videos, false, infoHashes, mpvDirectory);

    keepAlive.close();
    return result;
  } catch (e) {
    keepAlive.close();
    rethrow;
  }
}

String danmakuFileName(String downloadName) => "$downloadName.danmaku.json";

@riverpod
Future<List<Danmaku>> getDanmaku(Ref ref, {required Chapter episode}) async {
  final link = ref.keepAlive();
  Timer? expiry;
  ref
    ..onCancel(() => expiry = Timer(const Duration(minutes: 5), link.close))
    ..onResume(() => expiry?.cancel())
    ..onDispose(() => expiry?.cancel());
  final proxyServer = ref.read(androidProxyServerStateProvider);
  final save = ref.read(danmakuOptionsStateProvider).download;
  var comments = const <Danmaku>[];
  try {
    final name = downloadName(episode);
    final saved = await _savedDanmaku(episode, name);
    if (saved != null) return comments = saved;
    final downloaded =
        downloadRepository.getByChapterId(episode.id)?.isDownload ?? false;
    comments = await loadDanmaku(episode, proxyServer, quiet: downloaded);
    if (save && downloaded) {
      final dir = (await downloadedSubtitlesDirectory(episode)).parent;
      unawaited(saveDanmaku(comments, dir, name));
    }
    return comments;
  } finally {
    if (comments.isEmpty) link.close();
  }
}

Future<List<Danmaku>?> _savedDanmaku(Chapter episode, String name) async {
  for (final dir in await downloadDirectories(episode)) {
    try {
      final comments = await readSavedDanmaku(dir, name);
      if (comments != null) return comments;
    } catch (e, stack) {
      recordError(e, stack: stack, source: 'saved_danmaku');
    }
  }
  return null;
}

Future<List<Danmaku>> loadDanmaku(
  Chapter episode,
  String proxyServer, {
  bool quiet = true,
}) async {
  try {
    final manga = episode.manga.value!;
    final source = getSource(
      manga.lang!,
      manga.source!,
      manga.sourceId,
      installedOnly: true,
    );
    if (source == null) return const [];
    return await sourceWorkers.getDanmaku(
      source: source,
      url: episode.url!,
      proxyServer: proxyServer,
    );
  } catch (e, stack) {
    recordError(e, stack: stack, source: 'get_danmaku');
    if (!quiet) rethrow;
    return const [];
  }
}

Future<({List<Danmaku> comments, bool failed})> danmakuToKeep(
  Chapter episode,
  String proxyServer,
  DanmakuSearch Function(Chapter episode) searchOf,
) async {
  var ownFailed = false;
  try {
    final own = await loadDanmaku(episode, proxyServer, quiet: false);
    if (own.isNotEmpty) return (comments: own, failed: false);
  } catch (_) {
    ownFailed = true;
  }
  final search = searchOf(episode);
  final length = int.tryParse(episode.duration ?? '') ?? 0;
  if (length >= Duration.millisecondsPerMinute) {
    search.videoLength = Duration(milliseconds: length);
  }
  try {
    final comments = await search.everything();
    return (
      comments: comments,
      failed:
          ownFailed || (comments.isEmpty ? search.incomplete : search.cutShort),
    );
  } catch (e, stack) {
    recordError(e, stack: stack, source: 'get_danmaku');
    return (comments: const <Danmaku>[], failed: true);
  } finally {
    search.dispose();
  }
}

Future<void> saveDanmaku(
  List<Danmaku> comments,
  Directory dir,
  String name,
) async {
  if (comments.isEmpty) return;
  try {
    final file = File(p.join(dir.path, danmakuFileName(name)));
    final partial = File('${file.path}.part');
    await partial.writeAsString(jsonEncode(comments));
    await partial.rename(file.path);
  } catch (e, stack) {
    recordError(e, stack: stack, source: 'save_danmaku');
  }
}

List<Track> _tracksIn(Directory folder) {
  if (!folder.existsSync()) return [];
  final files = folder
      .listSync()
      .whereType<File>()
      .where((f) => !const {'.part', '.meta'}.contains(p.extension(f.path)))
      .toList();
  return [
    for (final file in files..sort((a, b) => compareNatural(a.path, b.path)))
      Track(
        label: p.basenameWithoutExtension(file.path),
        file: file.uri.toString(),
      ),
  ];
}

Future<List<Danmaku>?> readSavedDanmaku(Directory dir, String name) async {
  final file = File(p.join(dir.path, danmakuFileName(name)));
  if (!await file.exists()) return null;
  return [
    for (final e in jsonDecode(await file.readAsString()) as List)
      Danmaku.fromJson(e as Map),
  ];
}
