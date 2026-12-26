import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'removed_folders.g.dart';

@riverpod
Set<String> removedLocalFolders(Ref ref) =>
    (settingsRepository.currentOrNull?.removedLocalFolders ?? const []).toSet();
