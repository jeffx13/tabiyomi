import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/aidoku/filters.dart';
import 'package:mangayomi/eval/aidoku/service.dart';
import 'package:mangayomi/eval/aidoku/src/interpreter/rust_runner.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/source_code_errors.dart';
import 'package:mangayomi/src/rust/api/aidoku_wasm.dart' as rust;
import 'package:mangayomi/src/rust/frb_generated.dart';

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
    final runner = await AidokuRustRunner.create(
      bytes: utf8.encode(_source),
      sourceKey: 'bridge.en',
      requestHandler: (_) => throw StateError('no requests'),
      onDefaultSet: (key, value) => saved.add((key, value)),
    );
    expect(saved, [('bridge.en.token', 'abc')]);
    runner.dispose();
  }, skip: skip);

  test(
    'what a source asks the web for belongs to the call that asked',
    () async {
      final asked = <Object?>[];
      final runner = await AidokuRustRunner.create(
        bytes: utf8.encode(_asking),
        sourceKey: 'asking.en',
        requestHandler: (request) {
          asked.add((Zone.current[#who], request.url));
          return rust.AidokuNetResponse(
            statusCode: 200,
            headers: const [],
            body: Uint8List(0),
          );
        },
      );
      await Future.wait([
        for (final who in ['one', 'two'])
          runZoned(runner.getListings, zoneValues: {#who: who}),
      ]);
      expect(asked, [
        ('one', 'https://site.test/'),
        ('two', 'https://site.test/'),
      ]);
      runner.dispose();
    },
    skip: skip,
  );

  test(
    'a filter a source builds sends its ids and starts as it says',
    () async {
      const none = 0, some = 1, on = 1;
      final runner = await AidokuRustRunner.create(
        bytes: utf8.encode(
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
        sourceKey: 'filtering.en',
        requestHandler: (_) => throw StateError('no requests'),
      );
      final filters = await runner.getSearchFilters();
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
      runner.dispose();
    },
    skip: skip,
  );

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
