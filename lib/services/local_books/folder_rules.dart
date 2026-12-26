library;

import 'package:mangayomi/models/settings.dart' show LocalFolder;
import 'package:mangayomi/services/local_books/local_identity.dart'
    show folderOf;
import 'package:mangayomi/utils/app_identity.dart';

const iCloudDriveName = 'iCloud Drive';

String defaultFolderName(String path) {
  final name = LocalFolder.fromPath(path: path).name ?? 'Local';
  return name == 'com~apple~CloudDocs' || name == 'Mobile Documents'
      ? iCloudDriveName
      : name;
}

String comparablePath(String path, {required bool ignoreCase}) {
  var s = path.trim().replaceAll('\\', '/').replaceAll(RegExp('/+'), '/');
  if (s.startsWith('/private/')) s = s.substring('/private'.length);
  while (s.length > 1 && s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return ignoreCase ? s.toLowerCase() : s;
}

enum PathRelation { same, inside, around }

({LocalFolder folder, PathRelation relation})? overlappingFolder(
  String path,
  Iterable<LocalFolder> folders, {
  required bool ignoreCase,
}) {
  final picked = comparablePath(path, ignoreCase: ignoreCase);
  bool within(String inner, String outer) =>
      inner.startsWith(outer.endsWith('/') ? outer : '$outer/');
  for (final folder in folders) {
    final other = comparablePath(folder.path ?? '', ignoreCase: ignoreCase);
    if (other.isEmpty) continue;
    if (picked == other) {
      return (folder: folder, relation: PathRelation.same);
    }
    if (within(picked, other)) {
      return (folder: folder, relation: PathRelation.inside);
    }
    if (within(other, picked)) {
      return (folder: folder, relation: PathRelation.around);
    }
  }
  return null;
}

enum FolderPick { add, reconnect, overlap }

({FolderPick kind, LocalFolder? folder}) planFolderPick(
  String path,
  Iterable<LocalFolder> folders, {
  Set<String> unreachable = const {},
  required bool ignoreCase,
}) {
  final found = overlappingFolder(path, folders, ignoreCase: ignoreCase);
  if (found == null) return (kind: FolderPick.add, folder: null);
  if (found.relation == PathRelation.same &&
      unreachable.contains(found.folder.name)) {
    return (kind: FolderPick.reconnect, folder: found.folder);
  }
  return (kind: FolderPick.overlap, folder: found.folder);
}

enum NameProblem { empty, invalid, used }

NameProblem? checkFolderName(String name, Iterable<String> others) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return NameProblem.empty;
  if (trimmed.contains('/') || trimmed.contains('\\')) {
    return NameProblem.invalid;
  }
  final lower = trimmed.toLowerCase();
  return others.any((o) => o.trim().toLowerCase() == lower)
      ? NameProblem.used
      : null;
}

List<String> removedFolderNames(
  Iterable<String> removed, {
  String? removing,
  required Iterable<String> configured,
}) {
  final back = configured.toSet();
  return [
    for (final name in {...removed, ?removing})
      if (!back.contains(name)) name,
  ];
}

bool inRemovedFolder(String? link, Set<String> removed) =>
    removed.isNotEmpty && link != null && removed.contains(folderOf(link));

const _cloud = '/Mobile Documents/com~apple~CloudDocs';

List<String>? wayInFiles(String path, {required String phone, String? ours}) {
  final slashed = comparablePath(path, ignoreCase: false);
  final root = RegExp(
    '^.*($_cloud|/File Provider Storage'
    r'|/Containers/Data/Application/[^/]+/Documents)(?=/|$)',
  ).stringMatch(slashed);
  if (root == null) return null;
  return [
    root.endsWith(_cloud) ? iCloudDriveName : phone,
    if (root.endsWith('/Documents'))
      ours != null && root == comparablePath(ours, ignoreCase: false)
          ? appName
          : '…',
    ...slashed.substring(root.length).split('/').skip(1),
  ];
}

String shortLocation(String path, {String? home}) {
  final slashed = path.replaceAll('\\', '/');
  final at = slashed.indexOf(_cloud);
  if (at >= 0) {
    final rest = slashed.substring(at + _cloud.length);
    return rest.isEmpty ? iCloudDriveName : '$iCloudDriveName$rest';
  }
  if (home != null && home.isNotEmpty) {
    final h = home.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
    if (slashed == h) return '~';
    if (slashed.startsWith('$h/')) return '~${slashed.substring(h.length)}';
  }
  return slashed;
}

/// Never match by last name alone, other folders can share it
List<String> storageRelativeSuffixes(String dirPath) {
  final parts = dirPath
      .replaceAll('\\', '/')
      .split('/')
      .where((part) => part.isNotEmpty)
      .toList();
  return [
    if (parts.length > 2 && parts[0] == 'storage') parts.skip(2).join('/'),
    if (parts.length > 3 && parts[0] == 'mnt' && parts[1] == 'media_rw')
      parts.skip(3).join('/'),
  ];
}
