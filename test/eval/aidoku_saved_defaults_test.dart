import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/aidoku/defaults.dart';
import 'package:mangayomi/eval/aidoku/package.dart';
import 'package:mangayomi/eval/aidoku/src/store/settings_store.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';

import '../support/test_db.dart';

void main() {
  setUpAll(() async {
    await openTestDb();
  });

  test('what a source saves is there after a restart', () async {
    final source = Source()
      ..id = 7
      ..name = 'Saving'
      ..sourceCodeLanguage = SourceCodeLanguage.aidoku;
    isar.writeTxnSync(() => isar.sources.putSync(source));
    final defaults = AidokuDefaults(source);
    final store = SettingsStore.shared;
    final saved = {
      'token': 'abc',
      'numeric': '12',
      'seen': 3,
      'on': true,
      'tags': ['a', 'b'],
    };
    for (final MapEntry(:key, :value) in saved.entries) {
      defaults.keep('s.en', 's.en.$key', value);
    }
    defaults.keep('s.en', 's.en.gone', 'x');
    defaults.keep('s.en', 's.en.gone', null);
    await dbWriteQueue.run(() async {});

    store.clear();
    defaults.restore('s.en');

    for (final MapEntry(:key, :value) in saved.entries) {
      expect(store.object('s.en.$key'), value, reason: key);
    }
    expect(store.object('s.en.gone'), isNull);

    setPreferenceSetting(
      SourcePreference(
        key: 'token',
        sourceId: 7,
        editTextPreference: EditTextPreference(value: 'typed'),
      ),
      source,
    );
    await dbWriteQueue.run(() async {});
    store.clear();
    defaults.restore('s.en');
    expect(store.object('s.en.token'), 'typed');
  });

  test("a source's page shows what is stored before the source runs, and "
      'stores nothing', () async {
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'source.json',
          jsonEncode({
            'info': {'id': 'paged', 'name': 'Paged', 'version': 1},
          }),
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'settings.json',
          jsonEncode([
            {'type': 'text', 'key': 'token', 'title': 'Token'},
          ]),
        ),
      );
    final source = Source()
      ..id = 8
      ..name = 'Paged'
      ..lang = 'en'
      ..sourceCodeLanguage = SourceCodeLanguage.aidoku
      ..sourceCode = base64Encode(ZipEncoder().encode(archive));
    isar.writeTxnSync(() => isar.sources.putSync(source));
    final key = AidokuPackage.settingsKeyOf(source)!;
    AidokuDefaults(source).keep(key, '$key.token', 'its own');
    await dbWriteQueue.run(() async {});
    SettingsStore.shared.clear();

    final shown = preferencesOf(source).singleWhere((p) => p.key == 'token');
    expect(shown.editTextPreference?.value, 'its own');
    await dbWriteQueue.run(() async {});
    expect(sourcePreferenceRepository.getAllForSource(8), isEmpty);
    expect(
      sourcePreferenceRepository.findStringValueByKey(8, 'token')?.value,
      'its own',
    );
  });
}
