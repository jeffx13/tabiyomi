import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'package:mangayomi/services/uninstall_source.dart';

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

  test('a choice made on its page reaches a source as the kind it expects, '
      'now and after a restart', () async {
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'source.json',
          jsonEncode({
            'info': {'id': 'kinds', 'name': 'Kinds', 'version': 1},
          }),
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'settings.json',
          jsonEncode([
            {
              'type': 'segment',
              'key': 'quality',
              'options': ['Low', 'High'],
              'default': 0,
            },
            {
              'type': 'stepper',
              'key': 'columns',
              'minimumValue': 1,
              'maximumValue': 4,
              'default': 2,
            },
            {
              'type': 'picker',
              'key': 'server',
              'values': ['a', 'b'],
              'titles': ['First', 'Second'],
            },
            {
              'type': 'editable-list',
              'key': 'blocked',
              'default': ['Gore'],
            },
          ]),
        ),
      );
    final source = Source()
      ..id = 9
      ..name = 'Kinds'
      ..lang = 'en'
      ..sourceCodeLanguage = SourceCodeLanguage.aidoku
      ..sourceCode = base64Encode(ZipEncoder().encode(archive));
    isar.writeTxnSync(() => isar.sources.putSync(source));
    final store = SettingsStore.shared..clear();
    final rows = {for (final row in preferencesOf(source)) row.key: row};
    expect(rows['columns']!.listPreference!.entries, ['1', '2', '3', '4']);
    expect(rows['server']!.listPreference!.entries, ['First', 'Second']);
    expect(rows['blocked']!.editTextPreference!.value, 'Gore');

    rows['quality']!.listPreference!.valueIndex = 1;
    rows['columns']!.listPreference!.valueIndex = 2;
    rows['server']!.listPreference!.valueIndex = 1;
    rows['blocked']!.editTextPreference!.value = 'Gore, Mecha';
    for (final row in rows.values) {
      setPreferenceSetting(row, source);
    }
    await dbWriteQueue.run(() async {});
    final key = AidokuPackage.settingsKeyOf(source)!;
    void check() {
      expect(store.object('$key.quality'), 1);
      expect(store.object('$key.columns'), 3.0);
      expect(store.object('$key.server'), 'b');
      expect(store.object('$key.blocked'), ['Gore', 'Mecha']);
    }

    check();
    store.clear();
    AidokuDefaults(source).restore(key);
    expect(AidokuPackage(source).settings.key, key);
    check();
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

  test('a source uninstalled comes back without its sign-in', () async {
    final package = Archive()
      ..addFile(
        ArchiveFile.string(
          'source.json',
          jsonEncode({
            'info': {'id': 'signed', 'name': 'Signed', 'version': 1},
          }),
        ),
      );
    final source = Source()
      ..id = 11
      ..name = 'Signed'
      ..lang = 'en'
      ..isAdded = true
      ..sourceCodeLanguage = SourceCodeLanguage.aidoku
      ..sourceCode = base64Encode(ZipEncoder().encode(package));
    isar.writeTxnSync(() => isar.sources.putSync(source));
    final key = AidokuPackage.settingsKeyOf(source)!;
    AidokuDefaults(source).keep(key, '$key.token', 'abc');
    await dbWriteQueue.run(() async {});
    expect(SettingsStore.shared.object('$key.token'), 'abc');

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await uninstallSource(container, source);

    expect(SettingsStore.shared.object('$key.token'), isNull);
    expect(sourcePreferenceRepository.getStringValuesOf(11), isEmpty);
  });
}
