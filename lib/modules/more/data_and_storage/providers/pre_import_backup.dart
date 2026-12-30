import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/modules/more/data_and_storage/providers/backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/sign_ins_change.dart';
import 'package:mangayomi/utils/whole_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:path/path.dart' as p;
import 'package:mangayomi/utils/client_id.dart';
import 'package:mangayomi/utils/error_toast.dart';
part 'pre_import_backup.g.dart';

Future<String> createLibrarySafetyBackup() async {
  await backfillMissingClientIds();
  final dir = await _snapshotDirectory();
  return writeMangayomiBackupZip(directory: dir.path, safetyCopy: true);
}

Future<String> takeLibrarySafetyCopy(String description) async {
  final path = await createLibrarySafetyBackup();
  await writeLastLibrarySnapshot(
    LibrarySafetySnapshot(
      backupPath: path,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      description: description,
    ),
  );
  return path;
}

class LibrarySafetySnapshot {
  LibrarySafetySnapshot({
    required this.backupPath,
    required this.createdAt,
    required this.description,
  });

  final String backupPath;
  final int createdAt;
  final String description;

  Map<String, dynamic> toJson() => {
    'backupPath': backupPath,
    'createdAt': createdAt,
    'description': description,
  };

  /// iOS can move the app folder on update, so stored paths go stale
  factory LibrarySafetySnapshot.fromJson(
    Map<String, dynamic> json,
    String directory,
  ) => LibrarySafetySnapshot(
    backupPath: p.join(directory, p.basename(json['backupPath'] as String)),
    createdAt: json['createdAt'] as int,
    description: json['description'] as String,
  );
}

const maxLibrarySnapshots = 3;

Future<void> writeLastLibrarySnapshot(LibrarySafetySnapshot snapshot) async {
  final updated = [snapshot, ...await _allSnapshots()];
  for (final old in updated.skip(maxLibrarySnapshots)) {
    await deleteSafetyCopy(old.backupPath);
  }
  await _writeSnapshots(updated.take(maxLibrarySnapshots).toList());
}

Future<void> deleteSafetyCopy(String path) async {
  final file = File(path);
  if (await file.exists()) await file.delete();
  await SignInsChange.forget(path);
}

Future<void> removeLibrarySnapshot(String backupPath) async {
  final current = await _allSnapshots();
  await deleteSafetyCopy(backupPath);
  await _writeSnapshots(
    current.where((s) => s.backupPath != backupPath).toList(),
  );
}

Future<List<LibrarySafetySnapshot>> _readSnapshots(File file) async {
  if (!await file.exists()) return const [];
  try {
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! List) return const [];
    return [
      for (final json in decoded.cast<Map<String, dynamic>>())
        LibrarySafetySnapshot.fromJson(json, file.parent.path),
    ];
  } catch (error, stackTrace) {
    recordError(error, stack: stackTrace, source: 'pre_import_backup');
    return const [];
  }
}

@riverpod
Future<List<LibrarySafetySnapshot>> lastLibrarySnapshot(Ref ref) async {
  final valid = <LibrarySafetySnapshot>[];
  for (final snapshot in await _allSnapshots()) {
    if (await File(snapshot.backupPath).exists()) valid.add(snapshot);
  }
  return valid;
}

const _folder = 'pre_import_backup';
const _list = 'last_library_snapshot.json';

/// App-private folder since the copy holds accounts
Future<Directory> _snapshotDirectory() async {
  final support = await getApplicationSupportDirectory();
  return Directory(p.join(support.path, _folder)).create(recursive: true);
}

Future<File> _snapshotList() async =>
    File(p.join((await _snapshotDirectory()).path, _list));

Future<List<LibrarySafetySnapshot>> _allSnapshots() async =>
    _readSnapshots(await _snapshotList());

Future<void> _writeSnapshots(List<LibrarySafetySnapshot> kept) async {
  final list = await _snapshotList();
  await list.writeWholeString(jsonEncode([for (final s in kept) s.toJson()]));
}
