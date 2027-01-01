import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/late_meanings.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';

import '../../support/lookup_client.dart';
import '../../support/test_db.dart';
import 'dictionary_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final asked = <String>[];
  var dead = false;
  useLookupClient((r) {
    if (dead) throw const SocketException('no route');
    asked.add('${r.url}');
    final known =
        r.url.host == 'dict.youdao.com' &&
        RegExp('coaches|carriages').hasMatch('${r.url}');
    return http.Response(
      known ? jsonEncode(coaches) : '',
      known ? 200 : 404,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });
  setUp(() async {
    await openTestDb();
    asked.clear();
  });

  VocabularyWord word(String text, {String meaning = ''}) => VocabularyWord(
    word: text,
    lang: 'en',
    meaning: meaning,
    sentence: 'The $text rattled along.',
    bookTitle: 'A book',
  );
  VocabularyWord kept(String text) => vocabularyRepository.newest(text)!;

  test('a word saved offline gets its meaning once there is a connection, '
      'the others stay', () async {
    for (final w in [word('coaches'), word('inn', meaning: 'n. my own')]) {
      await vocabularyRepository.save(w);
    }
    var offline = true;
    final late = LateMeanings(
      BookReaderOptions.new,
      offline: () async => offline,
    );
    await late.fill();
    expect(kept('coaches').meaning, isEmpty);
    expect(asked, isEmpty);

    offline = false;
    await late.fill();
    final now = kept('coaches');
    expect(now.meaning, contains('教练'));
    expect((now.base, now.dictionary), ('coach', 'youdao'));
    expect(kept('inn').meaning, 'n. my own');
  });

  test('Wi-Fi without internet is no answer', () async {
    await vocabularyRepository.save(word('carriages'));
    final late = LateMeanings(
      BookReaderOptions.new,
      offline: () async => false,
    );
    dead = true;
    await late.fill();
    dead = false;
    expect(kept('carriages').meaning, isEmpty);
    await late.fill();
    expect(kept('carriages').meaning, contains('教练'));
  });

  test('a meaning emptied by hand stays empty', () async {
    await vocabularyRepository.save(word('coaches')..dictionary = '');
    await LateMeanings(
      BookReaderOptions.new,
      offline: () async => false,
    ).fill();
    expect(asked, isEmpty);
  });

  test('a word nothing knows is asked for once', () async {
    await vocabularyRepository.save(word('qwrtzl'));
    final late = LateMeanings(
      BookReaderOptions.new,
      offline: () async => false,
    );
    await late.fill();
    expect(kept('qwrtzl').meaning, isEmpty);
    expect(asked, isNotEmpty);
    asked.clear();
    await late.fill();
    expect(asked, isEmpty);
  });
}
