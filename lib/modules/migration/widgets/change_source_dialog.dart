import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/migration/services/mass_migration_service.dart';
import 'package:mangayomi/modules/migration/services/source_matches.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/services/releases/release_history.dart';
import 'package:mangayomi/services/source_code_errors.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

Future<void> showSourceCompareDialog(
  BuildContext context, {
  required Manga manga,
  required Source source,
  required List<MManga> results,
  required String title,
  required String confirmLabel,
  required Future<void> Function(
    BuildContext dialog,
    MManga picked,
    MManga preview,
  )
  onConfirm,

  bool compare = true,

  bool saysTwin = true,

  bool needsChapters = true,
}) => showDialog<void>(
  context: context,
  builder: (_) => _CompareDialog(
    manga: manga,
    source: source,
    results: results,
    title: title,
    confirmLabel: confirmLabel,
    onConfirm: onConfirm,
    compare: compare,
    saysTwin: saysTwin,
    needsChapters: needsChapters,
  ),
);

class _CompareDialog extends ConsumerStatefulWidget {
  const _CompareDialog({
    required this.manga,
    required this.source,
    required this.results,
    required this.title,
    required this.confirmLabel,
    required this.onConfirm,
    required this.compare,
    required this.saysTwin,
    required this.needsChapters,
  });

  final Manga manga;
  final Source source;
  final List<MManga> results;
  final String title;
  final String confirmLabel;
  final Future<void> Function(BuildContext, MManga, MManga) onConfirm;
  final bool compare;
  final bool saysTwin;
  final bool needsChapters;

  @override
  ConsumerState<_CompareDialog> createState() => _CompareDialogState();
}

class _CompareDialogState extends ConsumerState<_CompareDialog> {
  late MManga _picked = widget.results.first;

  final _lost = Expando<List<String>>();

  bool _busy = false;

  Future<void> _confirm(MManga preview) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onConfirm(context, _picked, preview);
    } catch (e, s) {
      toastError(e, stack: s, source: 'migrate');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickAnother() async {
    final l10n = context.l10n;
    final picked = await showShioriChoice<MManga>(
      context,
      title: l10n.mass_migration_choose_another_result,
      selected: _picked,
      options: [
        for (final result in widget.results)
          ShioriChoice(
            result,
            result.name ?? l10n.mass_migration_unknown_title,
            subtitle: [
              if ((result.author ?? '').trim().isNotEmpty) result.author!,
              if ((result.artist ?? '').trim().isNotEmpty) result.artist!,
            ].join(' · '),
          ),
      ],
    );
    if (picked != null && mounted) setState(() => _picked = picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final detail = getDetailProvider(url: _picked.link!, source: widget.source);
    final preview = ref.watch(detail);
    ref.listen(detail, (_, next) {
      if (next case AsyncError(:final error, :final stackTrace)) {
        SourceCodeErrors.report(widget.source, 'Detail', error, stackTrace);
      }
    });
    final twin = widget.compare && widget.saysTwin
        ? twinInLibrary(widget.manga, widget.source, _picked.link)
        : null;
    return PopScope(
      canPop: !_busy,
      child: ShioriDialog(
        title: widget.title,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ShioriSpace.s12,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ShioriSpace.s4,
              children: [
                Text(
                  _picked.name ?? l10n.mass_migration_unknown_title,
                  style: context.shiori.text.row.copyWith(
                    color: context.shiori.color.fg,
                  ),
                ),
                Text(
                  [
                    widget.source.name ?? '',
                    languageName(context, widget.source.lang ?? ''),
                  ].where((part) => part.isNotEmpty).join(' · '),
                  style: context.shiori.caption,
                ),
              ],
            ),
            if (widget.compare && hasDownloadsToLose(widget.manga))
              Text(
                l10n.migrate_deletes_downloads(1),
                style: context.shiori.caption.copyWith(
                  color: context.shiori.color.error.foreground,
                ),
              ),
            if (twin != null)
              Text(becomesOneInWords(l10n, widget.manga.itemType, twin)),
            if (widget.compare)
              if (preview case AsyncData(value: final preview)) ...[
                Text(_compared(preview), style: context.shiori.caption),
                for (final line in _losses(preview)) Text(line),
              ],
            switch (preview) {
              AsyncData(value: final preview) => _chapterList(preview),
              AsyncError(:final error) => ErrorState(
                compact: true,
                detail: error,
                onRetry: () => ref.invalidate(detail),
              ),
              _ => const SizedBox(
                height: 120,
                child: Center(child: ShioriLoading.inline()),
              ),
            },
            if (widget.results.length > 1)
              ShioriButton.quiet(
                label: l10n.mass_migration_choose_another_result,
                onPressed: _busy ? null : _pickAnother,
              ),
            if (_busy) const LinearProgressIndicator(),
          ],
        ),
        actions: [
          ShioriButton.quiet(
            label: l10n.cancel,
            onPressed: _busy ? null : () => Navigator.pop(context),
          ),
          ShioriButton(
            label: widget.confirmLabel,
            onPressed: _busy
                ? null
                : switch (preview) {
                    AsyncData(value: final preview)
                        when !widget.needsChapters ||
                            (preview.chapters?.isNotEmpty ?? false) =>
                      () => _confirm(preview),
                    _ => null,
                  },
          ),
        ],
      ),
    );
  }

  List<String> _losses(MManga preview) => _lost[preview] ??= lossesInWords(
    context.l10n,
    widget.manga.itemType,
    leftBehind(widget.manga, widget.source, preview),
  );

  String _compared(MManga preview) {
    final l10n = context.l10n;
    final theirs = episodesListed(
      widget.manga.name ?? '',
      widget.source,
      preview,
    );
    final fetched = fetchedDates(theirs.map((c) => c.dateUpload));
    final dates = [
      for (final chapter in theirs)
        if (!fetched.contains(chapter.dateUpload))
          ?int.tryParse(chapter.dateUpload ?? ''),
    ];
    final count = countOfChapters(l10n, widget.manga.itemType, theirs.length);
    final mine = withoutTrailers(widget.manga.chaptersInOrder());
    final last = mine.lastWhereOrNull((c) => c.isRead ?? false);
    final place = last == null ? null : placeOf(widget.manga, last);
    return [
      dates.isEmpty
          ? l10n.migrate_theirs(count)
          : l10n.migrate_theirs_newest(
              count,
              dateFormat('${dates.max}', ref: ref, context: context),
            ),
      place == null
          ? l10n.migrate_yours(mine.length)
          : l10n.migrate_yours_read(
              mine.length,
              chapterNumberText(place.number),
            ),
    ].join(' ');
  }

  Widget _chapterList(MManga preview) {
    final l10n = context.l10n;
    final chapters = preview.chapters;
    if (chapters == null) {
      return Text(countOfChapters(l10n, widget.manga.itemType, 0));
    }
    final fetched = fetchedDates(chapters.map((c) => c.dateUpload));
    return SizedBox(
      height: context.height(0.4),
      width: context.width(1),
      child: CustomScrollView(
        slivers: [
          SuperSliverList.builder(
            itemCount: chapters.length,
            itemBuilder: (context, index) {
              final chapter = chapters[index];
              final date =
                  (chapter.dateUpload?.isNotEmpty ?? false) &&
                      !fetched.contains(chapter.dateUpload)
                  ? dateFormat(chapter.dateUpload!, ref: ref, context: context)
                  : '';
              final facts = [
                if (date.isNotEmpty) date,
                if (chapter.scanlator?.isNotEmpty ?? false) chapter.scanlator!,
              ].join(' · ');
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      chapter.name!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.shiori.text.row.copyWith(
                        color: context.shiori.color.fg,
                      ),
                    ),
                    if (facts.isNotEmpty)
                      Text(facts, style: context.shiori.caption),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
