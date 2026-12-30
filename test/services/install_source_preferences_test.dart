import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/service.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';
import 'package:mangayomi/services/get_source_preference.dart';

import '../support/test_db.dart';

void main() {
  const code = '''
class DefaultExtension extends MProvider {
    getHeaders(url) {
        return { "user-agent": new SharedPreferences().get("custom_user_agent") };
    }
    getSourcePreferences() {
        return [{
            key: "custom_user_agent",
            editTextPreference: {
                title: "User-Agent",
                summary: "",
                value: "test-agent",
                dialogTitle: "User-Agent",
                dialogMessage: "",
            },
        }];
    }
}
''';

  Source listed() => Source(
    id: 1064,
    name: 'Settings in headers',
    lang: 'en',
    baseUrl: 'https://example.test',
    sourceCode: null,
  )..sourceCodeLanguage = SourceCodeLanguage.javascript;

  setUp(() async {
    await openTestDb();
    await isar.writeTxn(() => isar.sources.put(listed()));
  });

  tearDown(() async {
    await dbWriteQueue.run(() async {});
  });

  test('a source reading a setting in its headers can be installed', () {
    final installing = listed()..sourceCode = code;
    final service = JsExtensionService(installing);
    addTearDown(service.dispose);

    expect(service.getHeaders(), {'user-agent': 'test-agent'});
  });

  test('a setting read twice before it is stored is stored once', () async {
    final source = listed()..sourceCode = code;
    for (var i = 0; i < 2; i++) {
      expect(
        getPreferenceValue(1064, 'custom_user_agent', source: source),
        'test-agent',
      );
    }
    await dbWriteQueue.run(() async {});
    expect(sourcePreferenceRepository.getAllForSource(1064), hasLength(1));
  });

  test("a setting of Mihon's keeps one row however often it changes", () async {
    SourcePreference setting(String value) => SourcePreference(
      sourceId: 1064,
      key: 'password',
      editTextPreference: EditTextPreference(title: 'Password', value: value),
    );
    final source = listed()
      ..sourceCodeLanguage = SourceCodeLanguage.mihon
      ..preferenceList = jsonEncode([setting('').toJson()]);
    await isar.writeTxn(
      () => isar.sourcePreferences.putAll([setting('first'), setting('next')]),
    );
    for (final value in ['last', '']) {
      setPreferenceSetting(setting(value), source);
      await dbWriteQueue.run(() async {});
    }
    expect(
      [
        for (final row in sourcePreferenceRepository.getAllForSource(1064))
          row.editTextPreference!.value,
      ],
      [''],
    );
    expect(source.preferenceList, isNot(contains('last')));
  });

  test("a setting is saved into the source's row as that is by now", () async {
    SourcePreference setting(String value) => SourcePreference(
      sourceId: 1064,
      key: 'password',
      editTextPreference: EditTextPreference(title: 'Password', value: value),
    );
    Source row() => listed()
      ..sourceCodeLanguage = SourceCodeLanguage.mihon
      ..preferenceList = jsonEncode([setting('').toJson()]);
    final opened = row()..version = '1.0.0';
    isar.writeTxnSync(() => isar.sources.putSync(row()..version = '1.1.0'));

    setPreferenceSetting(setting('new'), opened);
    await dbWriteQueue.run(() async {});

    final now = isar.sources.getSync(opened.id!)!;
    expect(now.version, '1.1.0');
    expect(now.preferenceList, contains('new'));
  });

  test(
    'an update brings stored settings to its code, keeping choices',
    () async {
      String code(String quality, String token) =>
          '''
class DefaultExtension extends MProvider {
    getSourcePreferences() {
        return [
            { key: "quality", listPreference: $quality },
            { key: "token", editTextPreference: { title: "Token", summary: "",
              value: $token, dialogTitle: "Token", dialogMessage: "" } },
        ];
    }
}
''';
      final previous = listed()
        ..version = '1.0.0'
        ..sourceCode = code(
          '{ title: "Quality", summary: "", valueIndex: 0, '
              'entries: ["1080p", "720p"], entryValues: ["1080", "720"] }',
          '"old"',
        );
      final updated = listed()
        ..version = '1.1.0'
        ..sourceCode = code(
          '{ title: "Quality", summary: "Now with 480p", valueIndex: 0, '
              'entries: ["480p", "720p", "1080p"], '
              'entryValues: ["480", "720", "1080"] }',
          '"new"',
        );
      final stored = getSourcePreference(source: previous);
      stored.firstWhere((p) => p.key == 'quality').listPreference!.valueIndex =
          1;
      await isar.writeTxn(() async {
        for (final p in stored) {
          await isar.sourcePreferences.put(p..sourceId = 1064);
        }
      });

      await refreshStoredPreferences(previous, updated);

      final quality = sourcePreferenceRepository
          .findByKey(1064, 'quality')!
          .listPreference!;
      expect(quality.entryValues![quality.valueIndex!], '720');
      expect(quality.summary, 'Now with 480p');
      final token = sourcePreferenceRepository.findByKey(1064, 'token')!;
      expect(token.editTextPreference!.value, 'new');
    },
  );
}
