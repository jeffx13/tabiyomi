import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/aidoku/engine.dart';
import 'package:mangayomi/eval/aidoku/filters.dart';
import 'package:mangayomi/eval/aidoku/service.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/http/image_download.dart';
import 'package:mangayomi/services/http/page_load_error.dart';
import 'package:mangayomi/services/source_code_errors.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_net.dart';
import 'package:mangayomi/src/rust/frb_generated.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';

const _source = r"""
(module
  (import "defaults" "set" (func $set (param i32 i32 i32 i32) (result i32)))
  (memory (export "memory") 1)
  (data (i32.const 0) "token")
  (data (i32.const 16) "\0c\00\00\00\00\00\00\00\03abc")
  (func (export "start")
    (drop (call $set (i32.const 0) (i32.const 5) (i32.const 4) (i32.const 16)))))
""";

const _flaky = r"""
(module
  (memory (export "memory") 1)
  (global $asked (mut i32) (i32.const 0))
  (data (i32.const 8) "\09\00\00\00\00\00\00\00\00")
  (func (export "get_listings") (result i32)
    (global.set $asked (i32.add (global.get $asked) (i32.const 1)))
    (select (i32.const -1) (i32.const 8)
      (i32.eq (global.get $asked) (i32.const 1)))))
""";

const _asking = r"""
(module
  (import "net" "init" (func $init (param i32) (result i32)))
  (import "net" "set_url" (func $url (param i32 i32 i32) (result i32)))
  (import "net" "send" (func $send (param i32) (result i32)))
  (memory (export "memory") 1)
  (data (i32.const 8) "\09\00\00\00\00\00\00\00\00")
  (data (i32.const 32) "https://site.test/")
  (func (export "get_listings") (result i32) (local $r i32)
    (local.set $r (call $init (i32.const 0)))
    (drop (call $url (local.get $r) (i32.const 32) (i32.const 18)))
    (drop (call $send (local.get $r)))
    (i32.const 8)))
""";

const _drawing = r"""
(module
  (import "net" "init" (func $init (param i32) (result i32)))
  (import "net" "set_url" (func $url (param i32 i32 i32) (result i32)))
  (import "net" "set_header"
    (func $header (param i32 i32 i32 i32 i32) (result i32)))
  (import "net" "set_body" (func $body (param i32 i32 i32) (result i32)))
  (import "canvas" "new_context" (func $canvas (param f32 f32) (result i32)))
  (import "canvas" "get_image" (func $image (param i32) (result i32)))
  (memory (export "memory") 1)
  (data (i32.const 32) "https://img.test/a")
  (data (i32.const 64) "Referer")
  (data (i32.const 80) "mine")
  ;; One page: an address, what was said of it, and nothing more.
  (data (i32.const 128)
    "\15\00\00\00\00\00\00\00\01\00\01p\01\01\01k\01v\00\00\00")
  (data (i32.const 256) "\09\00\00\00\00\00\00\00")
  ;; A descriptor below 64 is written as its double.
  (func $told (param $id i32) (result i32)
    (i32.store8 (i32.const 264) (i32.shl (local.get $id) (i32.const 1)))
    (i32.const 256))
  (func (export "get_page_list") (param i32 i32) (result i32) (i32.const 128))
  (func (export "get_image_request") (param i32 i32) (result i32) (local $r i32)
    (local.set $r (call $init (i32.const 1)))
    (drop (call $url (local.get $r) (i32.const 32) (i32.const 18)))
    (drop (call $header (local.get $r)
      (i32.const 64) (i32.const 7) (i32.const 80) (i32.const 4)))
    (drop (call $body (local.get $r) (i32.const 80) (i32.const 4)))
    (call $told (local.get $r)))
  (func (export "process_page_image") (param i32 i32) (result i32)
    (call $told (call $image
      (call $canvas (f32.const 3) (f32.const 2)))))
  (func (export "process_cover_image") (param i32) (result i32)
    (call $told (call $image
      (call $canvas (f32.const 2) (f32.const 3))))))
""";

const _failing = r"""
(module
  (memory (export "memory") 1)
  (func (export "get_image_request") (param i32 i32) (result i32) unreachable)
  (func (export "process_cover_image") (param i32) (result i32) unreachable))
""";

String _filtering(List<int> list) {
  final size = list.length + 8;
  final data = [
    size & 255,
    size >> 8,
    0,
    0,
    0,
    0,
    0,
    0,
    ...list,
  ].map((b) => '\\${b.toRadixString(16).padLeft(2, '0')}').join();
  return '(module (memory (export "memory") 1) (data (i32.const 8) "$data") '
      '(func (export "get_filters") (result i32) (i32.const 8)))';
}

List<int> _text(String s) => [s.length, ...utf8.encode(s)];
List<int> _texts(List<String> all) => [
  all.length,
  for (final s in all) ..._text(s),
];

String _package(String wasm) {
  const info = {
    'info': {'id': 'flaky', 'name': 'Flaky', 'version': 1},
  };
  final archive = Archive()
    ..addFile(ArchiveFile.string('source.json', jsonEncode(info)))
    ..addFile(ArchiveFile.string('main.wasm', wasm));
  return base64Encode(ZipEncoder().encode(archive));
}

void main() {
  final library = File(switch (Platform.operatingSystem) {
    'macos' => 'rust/target/debug/librust_lib_mangayomi.dylib',
    'linux' => 'rust/target/debug/librust_lib_mangayomi.so',
    _ => 'rust/target/debug/rust_lib_mangayomi.dll',
  });
  final skip = library.existsSync()
      ? null
      : 'Build the Rust crate first: cargo build --lib in rust/';

  setUpAll(() async {
    if (skip != null) return;
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(library.absolute.path),
    );
  });

  test("a source's defaults.set reaches the app", () async {
    final saved = <(String, Object?)>[];
    final engine = await AidokuEngine.start(
      utf8.encode(_source),
      settingsKey: 'bridge.en',
      answer: (_) => throw StateError('no requests'),
      onDefaultSet: (key, value) => saved.add((key, value)),
    );
    expect(saved, [('bridge.en.token', 'abc')]);
    engine.dispose();
  }, skip: skip);

  test(
    'what a source asks the web for belongs to the call that asked',
    () async {
      final asked = <Object?>[];
      final engine = await AidokuEngine.start(
        utf8.encode(_asking),
        settingsKey: 'asking.en',
        answer: (request) {
          asked.add((Zone.current[#who], request.url));
          return AidokuNetResponse(
            statusCode: 200,
            url: request.url,
            headers: const [],
            body: Uint8List(0),
          );
        },
      );
      await Future.wait([
        for (final who in ['one', 'two'])
          runZoned(engine.getListings, zoneValues: {#who: who}),
      ]);
      expect(asked, [
        ('one', 'https://site.test/'),
        ('two', 'https://site.test/'),
      ]);
      engine.dispose();
    },
    skip: skip,
  );

  test(
    'a filter a source builds sends its ids and starts as it says',
    () async {
      const none = 0, some = 1, on = 1;
      final engine = await AidokuEngine.start(
        utf8.encode(
          _filtering([
            3,
            some,
            ..._text('genre'),
            some,
            ..._text('Genre'),
            none,
            ..._text('multi-select'),
            none,
            some,
            on,
            none,
            ..._texts(['Action', 'Drama']),
            some,
            ..._texts(['1', '2']),
            none,
            some,
            ..._texts(['2']),
            some,
            ..._text('done'),
            none,
            none,
            ..._text('check'),
            some,
            ..._text('Completed'),
            none,
            some,
            on,
            some,
            ..._text('by'),
            some,
            ..._text('Sort'),
            none,
            ..._text('sort'),
            none,
            ..._texts(['Newest', 'Popular']),
            some,
            2,
            some,
            on,
          ]),
        ),
        settingsKey: 'filtering.en',
        answer: (_) => throw StateError('no requests'),
      );
      final filters = await engine.getFilters();
      final [genres, done, by] = appFiltersOf(filters).filters;
      expect(
        [
          for (final g in (genres as GroupFilter).state)
            ((g as TriStateFilter).name, g.value, g.state),
        ],
        [('Action', '1', 0), ('Drama', '2', 2)],
      );
      expect((done as CheckBoxFilter).name, 'Completed');
      expect(done.state, isTrue);
      expect((by as SortFilter).state.index, 1);
      expect(by.state.ascending, isTrue);
      engine.dispose();
    },
    skip: skip,
  );

  test('the picture of a page is asked for and made by its source', () async {
    final service = AidokuExtensionService(
      Source()
        ..id = 6
        ..name = 'Drawing'
        ..sourceCodeLanguage = SourceCodeLanguage.aidoku
        ..sourceCode = _package(_drawing),
    );
    final [page] = await service.getPageList('/title');
    expect(page.url, 'p');
    expect(page.forSource, {'k': 'v'});

    final asked = <Object?>[];
    FetchPicture answering(FutureOr<Uint8List> Function() answer) =>
        (url, {method = 'GET', headers = const {}, body}) async {
          asked.add((url, method, '$headers', utf8.decode(body!)));
          return answer();
        };
    Future<Uint8List> pictureWhere(FutureOr<Uint8List> Function() answer) =>
        service.getPicture(page, answering(answer));
    Matcher picture(int width, int height) => isA<Uint8List>()
        .having(isPngImage, 'a PNG', isTrue)
        .having(
          (png) => ByteData.sublistView(png, 16),
          'its size',
          isA<ByteData>()
              .having((size) => size.getUint32(0), 'width', width)
              .having((size) => size.getUint32(4), 'height', height),
        );
    expect(await pictureWhere(() => utf8.encode('mixed up')), picture(3, 2));
    expect(asked, [('https://img.test/a', 'POST', '{Referer: mine}', 'mine')]);
    expect(
      await pictureWhere(
        () => throw const PageLoadError(PageFailure.notFound, status: 404),
      ),
      picture(3, 2),
    );
    await expectLater(
      pictureWhere(() => throw const PageLoadError(PageFailure.noConnection)),
      throwsA(isA<PageLoadError>()),
    );

    asked.clear();
    expect(
      await service.getCover('c', answering(() => utf8.encode('{"at": 1}'))),
      picture(2, 3),
    );
    expect(asked, [('https://img.test/a', 'POST', '{Referer: mine}', 'mine')]);
    service.dispose();
  }, skip: skip);

  test('a cover shows without the code of its source', () async {
    for (final wasm in [_failing, '(module']) {
      final service = AidokuExtensionService(
        Source()
          ..id = 7
          ..name = 'Failing'
          ..sourceCodeLanguage = SourceCodeLanguage.aidoku
          ..sourceCode = _package(wasm),
      );
      final asked = <String>[];
      final cover = await service.getCover('c', (
        url, {
        method = 'GET',
        headers = const {},
        body,
      }) async {
        asked.add(url);
        return utf8.encode('as it is');
      });
      expect(utf8.decode(cover), 'as it is');
      expect(asked, ['c']);
      service.dispose();
    }
  }, skip: skip);

  test('calls made together ask for the listings once', () async {
    final service = AidokuExtensionService(
      Source()
        ..id = 5
        ..name = 'Flaky'
        ..sourceCodeLanguage = SourceCodeLanguage.aidoku
        ..sourceCode = _package(_flaky),
    );
    await Future.wait([service.fetchFilterList(), service.fetchFilterList()]);
    expect(service.supportsLatest, isTrue, reason: 'one ask, which failed');
    service.dispose();
  }, skip: skip);

  test('listings that failed to load are asked for again', () async {
    final service = AidokuExtensionService(
      Source()
        ..id = 4
        ..name = 'Flaky'
        ..sourceCodeLanguage = SourceCodeLanguage.aidoku
        ..sourceCode = _package(_flaky),
    );
    await service.fetchFilterList();
    await pumpEventQueue();
    expect(SourceCodeErrors.of(4)?.what, 'Listings');
    expect(service.supportsLatest, isTrue, reason: 'not known yet');

    expect((await service.getLatestUpdates(1)).list, isEmpty);
    expect(service.supportsLatest, isFalse, reason: 'it has none');
    service.dispose();
  }, skip: skip);
}
