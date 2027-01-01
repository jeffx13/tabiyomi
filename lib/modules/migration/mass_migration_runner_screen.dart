import 'dart:async';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/migration/change_source_screen.dart';
import 'package:mangayomi/modules/migration/models/mass_migration_models.dart';
import 'package:mangayomi/modules/migration/services/mass_migration_match.dart';
import 'package:mangayomi/modules/migration/services/mass_migration_service.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_applying_phase.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_matching_phase.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_resolved_item_card.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_summary_phase.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_widgets.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:shiori/shiori.dart';

enum _MassMigrationPhase { matching, review, applying, summary }

class MassMigrationRunnerScreen extends ConsumerStatefulWidget {
  const MassMigrationRunnerScreen({
    required this.groups,
    required this.destinationSource,
    super.key,
  });

  final List<MassMigrationSourceGroup> groups;
  final Source destinationSource;

  @override
  ConsumerState<MassMigrationRunnerScreen> createState() =>
      _MassMigrationRunnerScreenState();
}

class _MassMigrationRunnerScreenState
    extends ConsumerState<MassMigrationRunnerScreen> {
  _MassMigrationPhase _phase = _MassMigrationPhase.matching;
  int _currentIndex = 0;

  var _moving = const <MassMigrationResolvedItem>[];

  final _moved = <int>{};
  final _failed = <int, String>{};
  final Set<int> _loadingCandidateIndexes = {};
  final List<MassMigrationResolvedItem> _resolvedItems = [];

  List<int> _order = const [];

  final Set<int?> _withDownloads = {};

  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    // A locked phone would stop the matching
    KeepAwake.hold(this);
    unawaited(_processAllItems());
  }

  @override
  void dispose() {
    KeepAwake.release(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy =
        _phase == _MassMigrationPhase.matching ||
        _phase == _MassMigrationPhase.applying;
    final done = _phase == _MassMigrationPhase.summary;
    final reviewing =
        _phase == _MassMigrationPhase.review && _resolvedItems.isNotEmpty;
    return PopScope(
      canPop: !busy && !reviewing && !done,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (done) return _exitMassMigrationFlow();
        final navigator = Navigator.of(context);
        final leave = await showShioriConfirm(
          context,
          title: l10n.mass_migration_leave_title,
          message: l10n.mass_migration_leave_msg,
          confirmLabel: l10n.stop,
          cancelLabel: l10n.cancel,
          destructive: true,
        );
        if (leave && mounted) navigator.pop();
      },
      child: _scaffold(context),
    );
  }

  Widget _scaffold(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.mass_migration_title)),
      body: switch (_phase) {
        _MassMigrationPhase.matching => MassMigrationMatchingPhase(
          groups: widget.groups,
          destinationSource: widget.destinationSource,
          currentIndex: _currentIndex,
          resolvedItems: _resolvedItems,
        ),
        _MassMigrationPhase.review => _buildReviewPhase(context),
        _MassMigrationPhase.applying => MassMigrationApplyingPhase(
          destinationSource: widget.destinationSource,
          groups: widget.groups,
          selectedItems: _moving,
          currentIndex: _currentIndex,
        ),
        _MassMigrationPhase.summary => _buildSummary(context),
      },
    );
  }

  Widget _buildSummary(BuildContext context) {
    final l10n = context.l10n;
    final moved = [
      for (final item in _resolvedItems)
        if (_moved.contains(item.sourceItem.id)) item,
    ];
    return MassMigrationSummaryPhase(
      moved: moved.length,
      total: _resolvedItems.length,
      to: {for (final item in moved) _to(item).name ?? ''}.join(', '),
      lost: _lossesOf(moved),
      left: [
        for (final (i, item) in _resolvedItems.indexed)
          if (!_moved.contains(item.sourceItem.id)) _leftTitle(l10n, i, item),
      ],
      onExit: _exitMassMigrationFlow,
    );
  }

  LeftTitle _leftTitle(
    AppLocalizations l10n,
    int index,
    MassMigrationResolvedItem item,
  ) {
    final episodes = widget.groups.itemType == ItemType.anime;
    final failed = _failed[item.sourceItem.id];
    final (String why, String? label, VoidCallback? act) = failed != null
        ? (failed, l10n.retry, () => _move([item]))
        : item.errorMessage != null
        ? (item.errorMessage!, l10n.retry, () => _matchAndMove(index))
        : !item.hasMatch
        ? (
            l10n.no_match_at(_to(item).name ?? ''),
            l10n.search,
            () => _searchAndMove(index),
          )
        : !item.destinationHasChapters
        ? (
            episodes
                ? l10n.mass_migration_no_destination_episodes
                : l10n.mass_migration_no_destination_chapters,
            l10n.search,
            () => _searchAndMove(index),
          )
        : (l10n.not_selected, null, null);
    return (
      name: item.sourceItem.name ?? l10n.mass_migration_unknown_title,
      why: why,
      actionLabel: label,
      onAction: act,
      busy: _loadingCandidateIndexes.contains(index),
    );
  }

  Future<void> _searchAndMove(int index) async {
    if (!await _searchByHand(index) || !mounted) return;
    await _move([_resolvedItems[index]]);
  }

  Future<void> _matchAndMove(int index) async {
    final before = _resolvedItems[index];
    setState(() => _loadingCandidateIndexes.add(index));
    await _match([
      before.sourceItem,
    ], (_, item) => _resolvedItems[index] = item);
    if (!mounted) return;
    setState(() => _loadingCandidateIndexes.remove(index));
    final item = _resolvedItems[index];
    if (!item.shouldMigrate) return;
    final l10n = context.l10n;
    final other = _becomesOneWith(index);
    final warnings = [
      if (_withDownloads.contains(item.sourceItem.id))
        l10n.migrate_deletes_downloads(1),
      ..._lossesOf([item]),
      if (other != null) becomesOneInWords(l10n, widget.groups.itemType, other),
    ];
    if (warnings.isNotEmpty) {
      final go = await showShioriConfirm(
        context,
        title: item.sourceItem.name ?? l10n.mass_migration_unknown_title,
        message: warnings.join('\n\n'),
        confirmLabel: l10n.migrate,
        cancelLabel: l10n.cancel,
        destructive: true,
      );
      if (!mounted) return;
      if (!go) return setState(() => _resolvedItems[index] = before);
    }
    await _move([item]);
  }

  List<String> _lossesOf(Iterable<MassMigrationResolvedItem> items) =>
      lossesInWords(context.l10n, widget.groups.itemType, (
        marks: items.map((item) => item.lost.marks).sum,
        read: items.map((item) => item.lost.read).sum,
        place: false,
      ));

  Widget _buildReviewPhase(BuildContext context) {
    final l10n = context.l10n;
    final matchedCount = _resolvedItems.where((item) => item.hasMatch).length;
    final selectedCount = _resolvedItems
        .where((item) => item.shouldMigrate)
        .length;
    final failedCount = _resolvedItems
        .where((item) => item.errorMessage != null)
        .length;
    final noMatchCount = _resolvedItems
        .where((item) => !item.hasMatch && item.errorMessage == null)
        .length;
    final selected = _resolvedItems.where((item) => item.shouldMigrate);
    final losses = _lossesOf(selected);
    final losingDownloads = _resolvedItems
        .where(
          (item) =>
              item.shouldMigrate && _withDownloads.contains(item.sourceItem.id),
        )
        .length;

    final head = Padding(
      padding: const EdgeInsets.all(ShioriSpace.s16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(ShioriSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  MassMigrationSourceIcon(source: widget.destinationSource),
                  const SizedBox(width: ShioriSpace.s12),
                  Expanded(
                    child: Text(
                      l10n.mass_migration_review_matches(
                        widget.destinationSource.name ?? '',
                      ),
                      style: context.shiori.text.section.copyWith(
                        color: context.shiori.color.fg,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: ShioriSpace.s12),
              Text(
                [
                  if (matchedCount > 0)
                    l10n.mass_migration_found_matches(matchedCount),
                  if (noMatchCount > 0)
                    l10n.mass_migration_no_matches(noMatchCount),
                  l10n.mass_migration_selected_to_migrate(selectedCount),
                ].join(' · '),
                style: context.shiori.caption,
              ),
              if (losingDownloads > 0)
                Text(
                  l10n.migrate_deletes_downloads(losingDownloads),
                  style: context.shiori.caption.copyWith(
                    color: context.shiori.color.error.foreground,
                  ),
                ),
              for (final line in losses)
                Text(
                  line,
                  style: context.shiori.caption.copyWith(
                    color: context.shiori.color.error.foreground,
                  ),
                ),
              if (failedCount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: ShioriSpace.s8),
                  child: ShioriButton.secondary(
                    label: _retrying
                        ? l10n.mass_migration_loading
                        : l10n.retry_failed,
                    onPressed: _retrying ? null : _retryFailed,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: ShioriSpace.s16),
            itemCount: _resolvedItems.length + 1,
            itemBuilder: (context, row) {
              if (row == 0) return head;
              final index = _order[row - 1];
              final item = _resolvedItems[index];
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ShioriSpace.s16,
                  vertical: ShioriSpace.s8,
                ),
                child: MassMigrationResolvedItemCard(
                  item: item,
                  sourceGroup: widget.groups.of(item.sourceItem),
                  destinationSource: widget.destinationSource,
                  becomesOneWith: _becomesOneWith(index),
                  isLoadingCandidate: _loadingCandidateIndexes.contains(index),
                  onShouldMigrateChanged: (v) => _updateShouldMigrate(index, v),
                  onPickAnotherCandidate: () => _pickAnotherCandidate(index),
                  onSearchByHand: () => _searchByHand(index),
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(ShioriSpace.s16),
            child: SizedBox(
              width: double.infinity,
              child: ShioriButton(
                expand: true,
                onPressed: _retrying ? null : _startMigration,
                label: selectedCount == 0
                    ? l10n.mass_migration_finish_review
                    : l10n.mass_migration_migrate_selected(selectedCount),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Source _to(MassMigrationResolvedItem item) =>
      item.destination ?? widget.destinationSource;

  Manga? _becomesOneWith(int index) {
    final item = _resolvedItems[index];
    if (!item.shouldMigrate) return null;
    final moving = _resolvedItems.where((other) => other.shouldMigrate);
    for (final other in moving) {
      if (other != item &&
          _to(other).id == _to(item).id &&
          other.links.any(item.links.contains)) {
        return other.sourceItem;
      }
    }
    final ids = {for (final other in moving) other.sourceItem.id};
    return mangaRepository
        .titlesAt(_to(item), item.links)
        .firstWhereOrNull(
          (title) => (title.favorite ?? false) && !ids.contains(title.id),
        );
  }

  List<MassMigrationResolvedItem> _leavingFirst(
    Iterable<MassMigrationResolvedItem> items,
  ) {
    bool isInTheWay(MassMigrationResolvedItem item, Manga there) =>
        there.source == _to(item).name &&
        there.lang == _to(item).lang &&
        item.links.contains(there.link);
    final left = [...items];
    final ordered = <MassMigrationResolvedItem>[];
    while (left.isNotEmpty) {
      final next =
          left.firstWhereOrNull(
            (item) => !left.any(
              (other) => other != item && isInTheWay(item, other.sourceItem),
            ),
          ) ??
          left.first;
      left.remove(next);
      ordered.add(next);
    }
    return ordered;
  }

  Future<void> _processAllItems() async {
    final items = widget.groups.titles;
    final matched = List<MassMigrationResolvedItem?>.filled(items.length, null);
    await _match(items, (i, item) {
      matched[i] = item;
      _resolvedItems
        ..clear()
        ..addAll(matched.nonNulls);
    });

    if (!mounted) return;
    KeepAwake.release(this);
    setState(() {
      _phase = _MassMigrationPhase.review;
      _currentIndex = 0;
      _order = [for (var i = 0; i < _resolvedItems.length; i++) i]
          .sortedBy<num>(
            (i) => switch (_resolvedItems[i]) {
              MassMigrationResolvedItem(shouldMigrate: true) => 2,
              MassMigrationResolvedItem(canMigrate: true) => 1,
              _ => 0,
            },
          );
    });
  }

  Future<void> _retryFailed() async {
    final failed = [
      for (final (i, item) in _resolvedItems.indexed)
        if (item.errorMessage != null) i,
    ];
    setState(() => _retrying = true);
    KeepAwake.hold(this);
    await _match([for (final i in failed) _resolvedItems[i].sourceItem], (
      i,
      item,
    ) {
      if (_resolvedItems[failed[i]].errorMessage != null) {
        _resolvedItems[failed[i]] = item;
      }
    });
    if (!mounted) return;
    KeepAwake.release(this);
    setState(() => _retrying = false);
  }

  Future<void> _match(
    List<Manga> titles,
    void Function(int index, MassMigrationResolvedItem item) found,
  ) async {
    var next = 0;
    Future<void> work() async {
      while (mounted && next < titles.length) {
        final i = next++;
        setState(() {
          _currentIndex = i;
        });
        final manga = titles[i];
        if (hasDownloadsToLose(manga)) _withDownloads.add(manga.id);
        final item = await resolveMassMigrationItem(
          ref: ref,
          manga: manga,
          destinationSource: widget.destinationSource,
        );
        if (!mounted) return;
        setState(() => found(i, item));
      }
    }

    // Only two at once to go easy on the source
    await Future.wait([work(), work()]);
  }

  void _updateShouldMigrate(int index, bool shouldMigrate) => setState(
    () => _resolvedItems[index] = _resolvedItems[index].ticked(shouldMigrate),
  );

  Future<void> _pickAnotherCandidate(int index) async {
    final item = _resolvedItems[index];
    final l10n = context.l10n;
    final selected = await showShioriChoice<MManga>(
      context,
      title: l10n.mass_migration_choose_another_result,
      selected: item.selectedCandidate,
      options: [
        for (final candidate in item.searchResult.candidates)
          ShioriChoice(
            candidate,
            candidate.name ?? l10n.mass_migration_unknown_title,
            subtitle: [
              if ((candidate.author ?? '').trim().isNotEmpty) candidate.author!,
              if ((candidate.artist ?? '').trim().isNotEmpty) candidate.artist!,
            ].join(' · '),
          ),
      ],
    );

    if (selected == null || !mounted) return;

    setState(() {
      _loadingCandidateIndexes.add(index);
    });

    try {
      final preview = await ref.read(
        getDetailProvider(
          url: selected.link!,
          source: widget.destinationSource,
        ).future,
      );
      if (!mounted) return;
      setState(() {
        _resolvedItems[index] = resolvedTo(
          item.sourceItem,
          item.searchResult,
          picked: selected,
          preview: preview,
          source: widget.destinationSource,
          byHand: true,
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _resolvedItems[index] = MassMigrationResolvedItem(
          sourceItem: item.sourceItem,
          searchResult: item.searchResult,
          selectedCandidate: selected,
          errorMessage: failureInWords(error),
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingCandidateIndexes.remove(index);
        });
      }
    }
  }

  Future<bool> _searchByHand(int index) async {
    final item = _resolvedItems[index];
    final picked = await Navigator.of(context).push<PickedSource>(
      createRoute(page: ChangeSourceScreen(manga: item.sourceItem, pick: true)),
    );
    if (picked == null || !mounted) return false;
    if (hasDownloadsToLose(item.sourceItem)) {
      _withDownloads.add(item.sourceItem.id);
    }
    setState(() {
      _resolvedItems[index] = resolvedTo(
        item.sourceItem,
        item.searchResult,
        picked: picked.title,
        preview: picked.preview,
        source: picked.source,
        elsewhere: true,
        byHand: true,
      );
    });
    return true;
  }

  Future<void> _startMigration() =>
      _move(_leavingFirst(_resolvedItems.where((item) => item.shouldMigrate)));

  Future<void> _move(List<MassMigrationResolvedItem> items) async {
    setState(() {
      _phase = _MassMigrationPhase.applying;
      _moving = items;
      _currentIndex = 0;
    });
    KeepAwake.hold(this);
    for (final (i, item) in items.indexed) {
      if (!mounted) return;
      final id = item.sourceItem.id!;
      setState(() {
        _currentIndex = i;
        _failed.remove(id);
      });
      try {
        await migrateLibraryItem(
          ref: ref,
          oldManga: item.sourceItem,
          selectedManga: item.selectedCandidate!,
          preview: item.destinationPreview!,
          destinationSource: _to(item),
        );
        _moved.add(id);
      } catch (error, stackTrace) {
        recordError(
          error,
          stack: stackTrace,
          source: 'migrating ${item.sourceItem.name}',
        );
        _failed[id] = failureInWords(error);
      }
    }
    if (!mounted) return;
    KeepAwake.release(this);
    setState(() => _phase = _MassMigrationPhase.summary);
  }

  void _exitMassMigrationFlow() {
    Navigator.of(context)
        .popUntil((route) => route.settings.name != massMigrationRoute);
  }
}
