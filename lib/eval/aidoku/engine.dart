import 'dart:async';
import 'dart:typed_data';

import 'package:mangayomi/eval/aidoku/drawing.dart';
import 'package:mangayomi/eval/aidoku/js_manager.dart';
import 'package:mangayomi/eval/aidoku/log.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_net.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/interpreter.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/models.dart';
import 'package:mangayomi/src/rust/api/aidoku_wasm.dart';

class AidokuEngine {
  AidokuEngine._(this._source, this.features, this._js, this._turns);

  static Future<AidokuEngine> start(
    Uint8List wasm, {
    required String settingsKey,
    required FutureOr<AidokuNetResponse> Function(AidokuNetRequest) answer,
    void Function(String key, Object? value)? onDefaultSet,
    Iterable<String> Function()? cookieHosts,
  }) async {
    final js = AidokuJsManager(cookieHosts: cookieHosts);
    final turns = _Turns();
    final source = await AidokuSource.create(
      wasmBytes: wasm,
      sourceKey: settingsKey,
      requestHandler: (request) => turns.asker.run(() => answer(request)),
      printHandler: (line) {
        if (_defaultSetOf(line) case (final key, final value)) {
          try {
            onDefaultSet?.call(key, value);
          } catch (e, st) {
            // A throw here shows up as a source crash
            AidokuLog.error('Engine', 'keeping $key: $e', e, st);
          }
          return;
        }
        AidokuLog.printed(line);
      },
      jsHandler: js.answer,
      drawHandler: drawForAidoku,
    );
    return AidokuEngine._(source, await source.features(), js, turns);
  }

  final AidokuSource _source;
  final AidokuSourceFeatures features;
  final AidokuJsManager _js;
  final _Turns _turns;

  static (String, Object?)? _defaultSetOf(String message) {
    final parts = message.split('\u001e');
    if (parts.length < 4 || parts.first != '\u0001defaults') return null;
    final text = parts.sublist(3).join('\u001e');
    final Object? value = switch (parts[1]) {
      '1' => text == 'true',
      '2' => int.parse(text),
      '3' => double.parse(text),
      '4' => text,
      '5' => [
        for (final item in text.split('\u001f'))
          if (item.isNotEmpty) item,
      ],
      '6' => Uint8List.fromList([
        for (var i = 0; i + 1 < text.length; i += 2)
          int.parse(text.substring(i, i + 2), radix: 16),
      ]),
      _ => null,
    };
    return (parts[2], value);
  }

  Future<AidokuMangaPage> searchMangaList(
    String? query,
    int page,
    List<AidokuFilterValue> filters,
  ) => _turns.take(
    () => _source.searchMangaList(query: query, page: page, filters: filters),
  );

  Future<AidokuMangaPage> getMangaList(AidokuListing listing, int page) =>
      _turns.take(
        () => _source.getMangaList(
          listingId: listing.id,
          listingName: listing.name,
          page: page,
        ),
      );

  Future<AidokuManga> getMangaUpdate(AidokuManga manga) => _turns.take(
    () => _source.getMangaUpdate(
      manga: manga,
      needsDetails: true,
      needsChapters: true,
    ),
  );

  Future<List<AidokuPage>> getPageList(
    AidokuManga manga,
    AidokuChapter chapter,
  ) => _turns.take(() => _source.getPageList(manga: manga, chapter: chapter));

  Future<AidokuNetRequest?> getImageRequest(
    String url,
    Map<String, String> context,
  ) => _turns.take(
    () => _source.getImageRequest(url: url, context: _pairsOf(context)),
  );

  Future<Uint8List> processPageImage(
    AidokuPicture picture,
    Map<String, String> context,
  ) => _turns.take(
    () =>
        _source.processPageImage(picture: picture, context: _pairsOf(context)),
  );

  Future<Uint8List> processCoverImage(AidokuPicture picture) =>
      _turns.take(() => _source.processCoverImage(picture: picture));

  static List<(String, String)>? _pairsOf(Map<String, String> context) =>
      context.isEmpty
      ? null
      : [for (final MapEntry(:key, :value) in context.entries) (key, value)];

  Future<List<AidokuFilter>> getFilters() => _turns.take(_source.getFilters);

  Future<List<AidokuListing>> getListings() => _turns.take(_source.getListings);

  void dispose() {
    _source.dispose();
    _js.dispose();
  }
}

/// A source's engine takes one call at a time
class _Turns {
  Zone asker = Zone.current;
  Future<void> _last = Future.value();

  Future<T> take<T>(Future<T> Function() call) {
    final zone = Zone.current;
    final turn = _last.then((_) {
      asker = zone;
      return call();
    });
    _last = turn.then((_) {}, onError: (_) {});
    return turn;
  }
}
