import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/app_links/open_files.dart';
import 'package:mangayomi/modules/browse/sourceless/missing_sources.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_added.dart';
import 'package:mangayomi/modules/settings/downloads/pick_local_folder.dart';
import 'package:mangayomi/modules/source/widget/local_title_card.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart';
import 'package:mangayomi/services/local_books/local_folder_edits.dart';
import 'package:mangayomi/services/local_books/local_folder_providers.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/local_page_rules.dart';
import 'package:mangayomi/services/local_books/scan_report.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shiori/shiori.dart';

class _Found {
  _Found(this.reach);

  final FolderReach reach;
  final titles = <Manga>[];
  final unreadable = <UnreadableFile>[];
}

class OnboardingLocalFolderSection extends ConsumerStatefulWidget {
  const OnboardingLocalFolderSection({
    super.key,
    required this.before,
    required this.onOpened,
  });

  final List<LocalFolder> before;

  final VoidCallback onOpened;

  @override
  ConsumerState<OnboardingLocalFolderSection> createState() =>
      _OnboardingLocalFolderSectionState();
}

class _OnboardingLocalFolderSectionState
    extends ConsumerState<OnboardingLocalFolderSection> {
  final _found = <String, _Found>{};

  String? _downloads;

  Iterable<LocalFolder> get _added => ref
      .read(localFoldersStateProvider)
      .where((folder) => !widget.before.any((b) => b.name == folder.name));

  @override
  void initState() {
    super.initState();
    if (_added.isNotEmpty) _look();
  }

  Future<void> _look() async {
    final base = await StorageProvider().getDirectory();
    if (!mounted) return;
    final report = ref.read(localScanReportStateProvider);
    setState(() {
      _downloads = base == null ? null : p.join(base.path, 'downloads');
      _found
        ..clear()
        ..addEntries([
          for (final folder in report.folders)
            MapEntry(folder.name, _Found(folder.reach)),
        ]);
      for (final manga in mangaRepository.getLocalArchive()) {
        _found[folderOf(manga.link ?? '')]?.titles.add(manga);
      }
      for (final file in report.unreadable) {
        _found[folderOf(file.title)]?.unreadable.add(file);
      }
    });
  }

  Future<void> _openFiles() async {
    await pickAndOpenFiles(context, ref, videos: false);
    if (mounted && !mangaRepository.isLibraryEmpty()) widget.onOpened();
  }

  Future<void> _addFolder() async {
    final picked = await pickLocalFolder(context, ref);
    if (picked == null || !mounted) return;
    final name = picked.folder.name ?? '';
    if (!picked.added) {
      await ref.read(localScanProvider)(asked: true);
      if (mounted) botToast(context.l10n.local_folder_access_restored(name));
      return;
    }
    setState(() => _found.remove(name));
    await ref.read(localScanProvider)(asked: true);
  }

  Future<void> _remove(String name) async {
    await forgetUnusedTitles(name);
    if (mounted) ref.read(localFoldersStateProvider.notifier).remove(name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    ref.watch(localFoldersStateProvider);
    ref.listen(localScanReportStateProvider, (_, _) => _look());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isTv)
          ShioriSettingRow(
            icon: Symbols.file_open_rounded,
            title: l10n.onboarding_open_files,
            arrow: true,
            onTap: _openFiles,
          ),
        ShioriSettingRow(
          icon: Symbols.folder_open_rounded,
          title: l10n.onboarding_local_folder,
          subtitle: widget.before.isEmpty
              ? [
                  l10n.onboarding_local_any_type,
                  if (isIOS) l10n.pick_folder_hint,
                ].join('\n')
              : [
                  l10n.onboarding_local_existing(widget.before.length),
                  for (final folder in widget.before) ?folder.name,
                ].join(' · '),
          arrow: true,
          onTap: _addFolder,
        ),
        for (final folder in _added) _row(l10n, folder),
      ],
    );
  }

  Widget _row(AppLocalizations l10n, LocalFolder folder) {
    final name = folder.name ?? '';
    final found = _found[name];
    final inDownloads = switch (_downloads) {
      final downloads? => p.isWithin(downloads, folder.path ?? ''),
      null => false,
    };
    final (said, wrong) = switch (found) {
      null => (l10n.onboarding_local_scanning, false),
      _Found(reach: FolderReach.accessLost) => (
        l10n.local_folder_access_lost,
        true,
      ),
      _Found(reach: FolderReach.cantReach) => (
        l10n.local_folder_cant_reach,
        true,
      ),
      _Found(titles: [], unreadable: []) => (l10n.onboarding_local_empty, true),
      _Found(titles: [], unreadable: [final file, ...]) => (
        unreadableReasonLabel(context, file.reason),
        file.reason == UnreadableReason.cantRead,
      ),
      _ when inDownloads => (l10n.onboarding_local_in_downloads, true),
      _Found(:final titles) => (countedByKind(l10n, titles).join(' · '), false),
    };
    return OnboardingAdded(
      title: name,
      subtitle: said,
      titles: [
        for (final title in found?.titles ?? const <Manga>[])
          if (title.name case final name? when name.isNotEmpty) name,
        if (found?.titles.isEmpty ?? false) ...{
          for (final file in found!.unreadable) unreadableName(file),
        },
      ],
      busy: found == null,
      warn: wrong,
      onRemove: () => _remove(name),
    );
  }
}
