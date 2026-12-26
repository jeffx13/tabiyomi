import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/local_books/folder_rules.dart';
import 'package:mangayomi/services/local_books/local_directory_access.dart';
import 'package:mangayomi/services/local_books/local_folder_edits.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/removed_folders.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'local_folder_providers.g.dart';

@riverpod
class LocalFoldersState extends _$LocalFoldersState {
  @override
  List<LocalFolder> build() => storedLocalFolders(settingsRepository.current);

  void set(List<LocalFolder> value, {String? removing}) {
    final current = settingsRepository.current;
    state = normalizeLocalFolders(value);
    final folders = [LocalFolder(name: 'local'), ...state];
    final booksFolderName =
        folders.any((folder) => folder.name == current.booksFolderName)
        ? current.booksFolderName
        : folders.first.name;
    settingsRepository.update((s) {
      s
        ..namedLocalFolders = state
        ..removedLocalFolders = removedFolderNames(
          current.removedLocalFolders ?? const [],
          removing: removing,
          configured: state.map((f) => f.name ?? ''),
        )
        ..booksFolderName = booksFolderName;
    });
    ref.invalidate(booksFolderNameStateProvider);
    ref.invalidate(removedLocalFoldersProvider);
  }

  String add(String path) {
    set([...state, LocalFolder(name: defaultFolderName(path), path: path)]);
    return state.last.name ?? '';
  }

  Future<void> rename(String name, String newName) async {
    newName = newName.trim();
    if (newName == name) return;
    final booksFolder = settingsRepository.current.booksFolderName;
    await renameFolderRows(name, newName);
    set([
      for (final f in state)
        f.name == name ? LocalFolder(name: newName, path: f.path) : f,
    ]);
    if (booksFolder == name) {
      ref.read(booksFolderNameStateProvider.notifier).set(newName);
    }
  }

  void changeLocation(String name, String path) {
    final old = state.where((f) => f.name == name).firstOrNull?.path;
    set([
      for (final f in state)
        f.name == name ? LocalFolder(name: name, path: path) : f,
    ]);
    if (old == null) return;
    final kept = overlappingFolder(path, [
      LocalFolder(path: old),
    ], ignoreCase: foldersIgnoreCase);
    // A new folder inside the old one still needs the old one's access
    if (kept == null || kept.relation == PathRelation.around) {
      LocalDirectoryAccess.release(old);
    }
  }

  void remove(String name) {
    final path = state.where((f) => f.name == name).firstOrNull?.path;
    set(state.where((f) => f.name != name).toList(), removing: name);
    if (path != null) LocalDirectoryAccess.release(path);
  }

  void follow(String name, String from, String to) => set([
    for (final f in state)
      f.name == name && f.path == from ? LocalFolder(name: name, path: to) : f,
  ]);
}

@riverpod
class BooksFolderNameState extends _$BooksFolderNameState {
  @override
  String build() => settingsRepository.current.booksFolderName ?? 'local';

  void set(String value) {
    state = value;
    settingsRepository.update((s) => s.booksFolderName = value);
  }
}
