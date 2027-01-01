import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/modules/widgets/custom_sliver_grouped_list_view.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/extension/providers/extensions_provider.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/modules/browse/extension/widgets/foreign_updates_dialog.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/services/extension_install.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/modules/browse/extension/widgets/extension_list_tile_widget.dart';
import 'package:mangayomi/modules/browse/widgets/extension_server_warning_banner.dart';
import 'package:mangayomi/modules/settings/settings_pages.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class ExtensionScreen extends ConsumerStatefulWidget {
  final ItemType itemType;
  final String query;
  const ExtensionScreen({
    required this.query,
    required this.itemType,
    super.key,
  });

  @override
  ConsumerState<ExtensionScreen> createState() => _ExtensionScreenState();
}

class _ExtensionScreenState extends ConsumerState<ExtensionScreen> {
  final ScrollController controller = ScrollController();
  bool isUpdating = false;
  Future<void> _refreshSources() {
    return ref.refresh(
      fetchItemSourcesListProvider(
        id: null,
        reFresh: true,
        itemType: widget.itemType,
      ).future,
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> _updateInstalled(Source source, RepoIndexCache indexes) async {
    final installed = await sourceRepository.findByIdAsync(source.id!);
    if (installed == null || !(installed.isAdded ?? false)) return;
    await installExtensionUpdate(
      installed: installed,
      repos: ref.read(extensionsRepoStateProvider(source.itemType)),
      androidProxyServer: ref.read(androidProxyServerStateProvider),
      itemType: source.itemType,
      fetchSources: indexes.call,
    );
  }

  Future<void> _updateAll(List<Source> entries) async {
    final foreign = entries.where(isForeignUpdate).toList();
    var toUpdate = entries;
    if (foreign.isNotEmpty) {
      final choice = await showForeignUpdatesDialog(
        context,
        foreign: foreign,
        hasOthers: foreign.length < entries.length,
      );
      if (choice == null || !mounted) return;
      if (choice == ForeignUpdatesChoice.skipThem) {
        toUpdate = entries.where((s) => !isForeignUpdate(s)).toList();
      }
    }
    setState(() => isUpdating = true);
    final indexes = RepoIndexCache();
    try {
      for (final source in toUpdate) {
        try {
          await _updateInstalled(source, indexes);
        } catch (e, stack) {
          toastError(e, stack: stack, source: 'extension update all');
        }
      }
    } finally {
      if (mounted) setState(() => isUpdating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.read(
      fetchItemSourcesListProvider(
        id: null,
        reFresh: false,
        itemType: widget.itemType,
      ),
    );

    final streamExtensions = ref.watch(
      getExtensionsStreamProvider(widget.itemType),
    );
    final repositories = ref.watch(
      extensionsRepoStateProvider(widget.itemType),
    );
    final showNSFW = ref.watch(showNSFWStateProvider);
    final reading = ref.watch(readingReposProvider).contains(widget.itemType);

    final l10n = l10nLocalizations(context)!;
    final tvHorizontalInset = tvHorizontalSafeInset(context);

    return RefreshIndicator(
      onRefresh: _refreshSources,
      child: Padding(
        padding: EdgeInsets.only(
          top: isTv ? ShioriSpace.s12 : 0,
          left: tvHorizontalInset,
          right: tvHorizontalInset,
        ),
        child: streamExtensions.when(
          data: (data) {
            final runnable = data.where(sourceRunsHere);
            final filteredData = widget.query.isEmpty
                ? runnable.toList()
                : runnable
                      .where(
                        (element) =>
                            element.name?.toLowerCase().contains(
                              widget.query.toLowerCase(),
                            ) ??
                            false,
                      )
                      .toList();

            final updateEntries = <Source>[];
            final installedEntries = <Source>[];
            final notInstalledEntries = <Source>[];
            var showWarning = false;
            var allHidden = false;
            var allNsfw = false;

            for (var element in filteredData) {
              final isInstalled = element.isAdded ?? false;
              if (!isInstalled &&
                  repositories.any(
                    (e) => isSameRepo(e, element.repo) && (e.hidden ?? false),
                  )) {
                allHidden = true;
                continue;
              }
              if (!showNSFW && (element.isNsfw ?? false)) {
                allNsfw = true;
                continue;
              }
              if (element.sourceCodeLanguage == SourceCodeLanguage.mihon) {
                showWarning = true;
              }
              if (hasUpdate(element)) {
                updateEntries.add(element);
              } else if (isInstalled) {
                installedEntries.add(element);
              } else {
                notInstalledEntries.add(element);
              }
            }

            if (updateEntries.isEmpty &&
                installedEntries.isEmpty &&
                notInstalledEntries.isEmpty) {
              if (widget.query.isNotEmpty) {
                return ShioriEmptyState(
                  mood: ShioriMood.searching,
                  title: l10n.no_result,
                  compact: true,
                );
              }
              if (reading) return const _Loading();
              final below = pageBottomInsets(context);
              return LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: below,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(
                        0,
                        constraints.maxHeight - below.vertical,
                      ),
                    ),
                    child: Center(
                      child: ShioriEmptyState(
                        mood: ShioriMood.smiling,
                        title: repositories.isEmpty
                            ? l10n.no_extension_repositories
                            : l10n.no_extensions_listed,
                        message: repositories.isEmpty
                            ? null
                            : data.isNotEmpty && runnable.isEmpty
                            ? l10n.mihon_not_on_ios
                            : allNsfw
                            ? l10n.extensions_all_nsfw
                            : allHidden
                            ? l10n.extensions_repositories_hidden
                            : l10n.pull_to_refresh_extensions,
                        compact: true,
                        actionLabel: repositories.isEmpty
                            ? l10n.add_repository
                            : allNsfw
                            ? l10n.settings
                            : l10n.manage_repositories,
                        onAction: () => context.push(
                          repositories.isNotEmpty && allNsfw
                              ? SettingsPage.sources.route
                              : '/SourceRepositories',
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }
            return Scrollbar(
              interactive: true,
              controller: controller,
              thickness: isIOS ? null : 12,
              radius: const Radius.circular(ShioriShape.card),
              child: CustomScrollView(
                controller: controller,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (showWarning)
                    const SliverToBoxAdapter(
                      child: ExtensionServerWarningBanner(),
                    ),
                  if (updateEntries.isNotEmpty)
                    _buildUpdateSection(updateEntries, l10n),
                  if (installedEntries.isNotEmpty)
                    _buildInstalledSection(installedEntries, l10n),
                  if (notInstalledEntries.isNotEmpty)
                    _buildNotInstalledSection(notInstalledEntries),
                  SliverToBoxAdapter(
                    child: SizedBox(height: pageBottomInsets(context).bottom),
                  ),
                ],
              ),
            );
          },
          error: (error, _) => ErrorState(
            detail: error,
            onRetry: () {
              ref.invalidate(getExtensionsStreamProvider(widget.itemType));
              _refreshSources();
            },
          ),
          loading: () => const _Loading(),
        ),
      ),
    );
  }

  Widget _buildUpdateSection(List<Source> updateEntries, dynamic l10n) {
    return CustomSliverGroupedListView<Source, String>(
      elements: updateEntries,
      groupBy: (_) => "",
      groupSeparatorBuilder: (_) => ShioriSectionHeader(
        overline: true,
        title: l10n.update_pending,
        padding: const EdgeInsetsDirectional.fromSTEB(
          ShioriSpace.s16,
          ShioriSpace.s16,
          ShioriSpace.s8,
          ShioriSpace.s4,
        ),
        actionLabel: l10n.update_all,
        actionBusy: isUpdating,
        onAction: () => _updateAll(updateEntries),
      ),
      itemBuilder: (context, Source element) =>
          ExtensionListTileWidget(key: ValueKey(element.id), source: element),
      groupComparator: (group1, group2) => group1.compareTo(group2),
      itemComparator: compareSourceNames,
      order: GroupedListOrder.ASC,
    );
  }

  Widget _buildInstalledSection(List<Source> installedEntries, dynamic l10n) {
    return CustomSliverGroupedListView<Source, String>(
      elements: installedEntries,
      groupBy: (_) => "",
      groupSeparatorBuilder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(
          ShioriSpace.s16,
          ShioriSpace.s16,
          ShioriSpace.s16,
          ShioriSpace.s4,
        ),
        child: ShioriGroupLabel(l10n.installed),
      ),
      itemBuilder: (context, Source element) =>
          ExtensionListTileWidget(key: ValueKey(element.id), source: element),
      groupComparator: (group1, group2) => group1.compareTo(group2),
      itemComparator: compareSourceNames,
      order: GroupedListOrder.ASC,
    );
  }

  Widget _buildNotInstalledSection(List<Source> notInstalledEntries) {
    return CustomSliverGroupedListView<Source, String>(
      elements: notInstalledEntries,
      groupBy: (element) =>
          languageName(context, element.lang?.toLowerCase() ?? ''),
      groupSeparatorBuilder: (String groupByValue) => Padding(
        padding: const EdgeInsets.fromLTRB(
          ShioriSpace.s16,
          ShioriSpace.s16,
          ShioriSpace.s16,
          ShioriSpace.s4,
        ),
        child: ShioriGroupLabel(groupByValue),
      ),
      itemBuilder: (context, Source element) =>
          ExtensionListTileWidget(key: ValueKey(element.id), source: element),
      groupComparator: (group1, group2) => group1.compareTo(group2),
      itemComparator: compareSourceNames,
      order: GroupedListOrder.ASC,
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => ShioriLoadingRegion(
    label: context.l10n.loading,
    child: ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [for (var i = 0; i < 8; i++) const ShioriSkeletonRow()],
    ),
  );
}
