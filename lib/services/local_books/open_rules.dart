library;

enum DownloadResult { ready, timedOut, failed }

enum LocalFileProblem {
  folderNotSetUp,

  folderUnreachable,

  missing,

  elsewhere,

  notDownloaded,

  stillDownloading,
}

LocalFileProblem? localFileProblem({
  required bool folderSetUp,
  required bool folderReachable,
  required bool fileThere,
  bool wasHere = true,
  bool offloaded = false,
  DownloadResult? download,
}) {
  final gone = wasHere ? LocalFileProblem.missing : LocalFileProblem.elsewhere;
  if (!folderSetUp) return LocalFileProblem.folderNotSetUp;
  if (!folderReachable) return LocalFileProblem.folderUnreachable;
  if (download == DownloadResult.timedOut) {
    return LocalFileProblem.stillDownloading;
  }
  if (download == DownloadResult.failed) {
    return fileThere || offloaded ? LocalFileProblem.notDownloaded : gone;
  }
  if (fileThere) return null;
  return offloaded ? LocalFileProblem.notDownloaded : gone;
}

bool fileChangedSinceScan(String? saved, String current) =>
    (saved ?? '').isNotEmpty && current.isNotEmpty && saved != current;

bool isOutsideFolders(String path) =>
    path.startsWith('/') ||
    path.startsWith(r'\') ||
    RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);

String? unsupportedBookFormat(String path) {
  final dot = path.lastIndexOf('.');
  final extension = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  return const {'mobi', 'azw', 'azw3', 'fb2', 'fbz'}.contains(extension)
      ? extension.toUpperCase()
      : null;
}

String summarizeNames(List<String> names, {int shown = 3}) {
  final distinct = names.toSet().toList();
  final head = distinct.take(shown).join(', ');
  final more = distinct.length - shown;
  return more > 0 ? '$head +$more' : head;
}
