import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/delete_source.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/pre_import_backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/sign_ins_change.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/storage_usage.dart';
import 'package:mangayomi/modules/more/widgets/dialog_actions.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/local_books/local_titles.dart';
import 'package:mangayomi/services/sourceless_titles.dart';
import 'package:mangayomi/utils/error_toast.dart';

String _itemTypeLabel(BuildContext context, ItemType itemType) {
  final l10n = context.l10n;
  return switch (itemType) {
    ItemType.manga => l10n.manga,
    ItemType.anime => l10n.anime,
    ItemType.novel => l10n.novel,
  };
}

class DeleteSourceTile extends ConsumerWidget {
  const DeleteSourceTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return ShioriSettingRow(
      icon: Symbols.delete_sweep_rounded,
      title: l10n.delete_source_title,
      subtitle: l10n.delete_source_subtitle,
      destructive: true,
      onTap: () => _deleteSource(context, ref),
    );
  }
}

class SourcelessTitlesTile extends StatefulWidget {
  const SourcelessTitlesTile({super.key});

  @override
  State<SourcelessTitlesTile> createState() => _SourcelessTitlesTileState();
}

class _SourcelessTitlesTileState extends State<SourcelessTitlesTile> {
  final installed = sourceRepository.watchInstalled();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return StreamBuilder(
      stream: installed,
      builder: (context, _) {
        final count = sourcelessGroups().fold(
          0,
          (sum, group) => sum + group.titles.length,
        );
        return ShioriSettingChanges(
          onChanged: (_) {},
          child: ShioriSettingRow(
            icon: Symbols.extension_off_rounded,
            title: l10n.sourceless_title,
            value: count == 0
                ? l10n.sourceless_none
                : l10n.sourceless_count(count),
            onTap: () async {
              await context.push('/sourcelessTitles');
              if (mounted) setState(() {});
            },
          ),
        );
      },
    );
  }
}

class MergeDuplicateMangaTile extends ConsumerWidget {
  const MergeDuplicateMangaTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return ShioriSettingRow(
      icon: Symbols.join_full_rounded,
      title: l10n.merge_manga_title,
      subtitle: l10n.merge_manga_subtitle,
      onTap: () => _mergeDuplicateManga(context, ref),
    );
  }
}

Future<void> _deleteSource(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final container = ProviderScope.containerOf(context, listen: false);
  final groups = [
    for (final group in librarySourceGroups())
      if (!isOwnFiles(group.source)) group,
  ];
  if (groups.isEmpty) {
    botToast(l10n.delete_source_empty);
    return;
  }

  final group = await showShioriChoice<LibrarySourceGroup>(
    context,
    title: l10n.delete_source_pick_title,
    options: [
      for (final g in groups)
        ShioriChoice(
          g,
          g.lang.isEmpty
              ? g.source ?? l10n.unknown
              : '${g.source ?? l10n.unknown} (${g.lang})',
          subtitle:
              '${_itemTypeLabel(context, g.itemType)} · ${g.titles.length}',
        ),
    ],
  );
  if (group == null || !context.mounted) return;

  final name = group.source ?? l10n.unknown;
  final titles = group.titles.length;
  final records = recordsOf(group);
  final id = group.sourceId;
  final installed = id == null ? null : sourceRepository.getById(id);
  final extension = installed?.isAdded ?? false ? installed : null;
  var removeExtension = extension != null;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) => ShioriDialog(
        title: l10n.delete_source_confirm_title(
          '$name (${_itemTypeLabel(context, group.itemType)})',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ShioriSpace.s12,
          children: [
            Text(
              (group.itemType == ItemType.anime
                  ? l10n.delete_source_confirm_message_episodes
                  : l10n.delete_source_confirm_message)(
                titles,
                records.chapters,
                records.history,
                records.updates,
              ),
            ),
            Text(l10n.removed_titles_note),
            if (extension != null)
              ShioriSwitchRow(
                title: l10n.delete_source_also_remove_extension,
                value: removeExtension,
                onChanged: (on) => setState(() => removeExtension = on),
              ),
          ],
        ),
        actions: dialogCancelConfirmActions(
          dialogContext: dialogContext,
          confirmLabel: l10n.delete_source_button,
          confirmColor: context.shiori.color.error.foreground,
        ),
      ),
    ),
  );
  if (confirmed != true) return;

  final result = l10n.delete_source_result_message(titles, name);
  try {
    final copy = await takeLibrarySafetyCopy(result);
    container.invalidate(lastLibrarySnapshotProvider);
    await SignInsChange.record(
      copy,
      () => deleteSourceTitles(
        group,
        container,
        extension: removeExtension ? extension : null,
      ),
    );
    container.invalidate(storageUsageProvider);
    botToast(result);
  } catch (e, s) {
    toastError(
      e,
      stack: s,
      source: 'delete_source',
      message: l10n.delete_source_failed(errorToastMessage(e, maxLength: 120)),
    );
  }
}

Future<void> _mergeDuplicateManga(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final container = ProviderScope.containerOf(context, listen: false);
  final found = [
    for (final group in librarySourceGroups(favoritesOnly: true))
      for (final titles in titlesOfOneName(group.titles))
        (group: group, titles: titles),
  ];
  if (found.isEmpty) {
    botToast(l10n.merge_manga_none_found);
    return;
  }

  final picked = await showShioriChoice(
    context,
    title: l10n.merge_manga_pick_title,
    options: [
      for (final same in found)
        ShioriChoice(
          same,
          same.titles.first.name ?? '',
          subtitle: [
            _itemTypeLabel(context, same.group.itemType),
            isOwnFiles(same.group.source)
                ? l10n.own_files
                : same.group.source ?? l10n.unknown,
            '${same.titles.length}',
          ].join(' · '),
        ),
    ],
  );
  if (picked == null || !context.mounted) return;

  final mangaList = [...picked.titles];
  final chapterCounts = <int, int>{
    for (final m in mangaList) m.id!: chapterRepository.countByMangaId(m.id),
  };
  mangaList.sort(
    (a, b) => (chapterCounts[b.id!] ?? 0).compareTo(chapterCounts[a.id!] ?? 0),
  );

  final primary = await showShioriChoice<Manga>(
    context,
    title: l10n.merge_manga_choose_primary_title,
    message: l10n.merge_manga_choose_primary_message,
    selected: mangaList.first,
    options: [
      for (final m in mangaList)
        ShioriChoice(
          m,
          m.name ?? '',
          subtitle: countOfChapters(
            l10n,
            picked.group.itemType,
            chapterCounts[m.id!] ?? 0,
          ),
        ),
    ],
  );
  if (primary == null || !context.mounted) return;

  final others = mangaList.where((m) => m.id != primary.id).toList();
  final preview = previewMergeManga(primary, others);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return ShioriDialog(
        title: l10n.merge_preview_title,
        content: Text(
          (picked.group.itemType == ItemType.anime
              ? l10n.merge_manga_preview_message_episodes
              : l10n.merge_manga_preview_message)(
            preview.totalChapters,
            preview.duplicateChapters,
            preview.keptChapters,
            preview.duplicateTracks,
          ),
        ),
        actions: dialogCancelConfirmActions(
          dialogContext: dialogContext,
          confirmLabel: l10n.merge_manga_button,
        ),
      );
    },
  );
  if (confirmed != true || !context.mounted) return;

  try {
    await takeLibrarySafetyCopy(
      l10n.merge_manga_result_message(others.length, primary.name ?? ''),
    );
    container.invalidate(lastLibrarySnapshotProvider);
    await mergeMangaGroup(primary, others);
    botToast(
      l10n.merge_manga_result_message(others.length, primary.name ?? ''),
    );
  } catch (e, s) {
    toastError(
      e,
      stack: s,
      source: 'merge_manga',
      message: l10n.merge_manga_failed(errorToastMessage(e, maxLength: 120)),
    );
  }
}
