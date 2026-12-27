import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/settings/browse/add_repository_dialog.dart';
import 'package:mangayomi/modules/settings/browse/repositories.dart';
import 'package:mangayomi/modules/browse/sources/widgets/source_list_tile.dart';
import 'package:mangayomi/modules/widgets/refresh_action.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/services/external_browser.dart';

class SourceRepositories extends ConsumerStatefulWidget {
  const SourceRepositories({super.key});

  @override
  ConsumerState<SourceRepositories> createState() => _SourceRepositoriesState();
}

class _SourceRepositoriesState extends ConsumerState<SourceRepositories> {
  Future<void> _launchInBrowser(Uri url) async {
    if (!await ExternalBrowser.open(url.toString()) && mounted) {
      botToast(context.l10n.could_not_launch_url(url.toString()));
    }
  }

  Future<void> _refresh() => Future.wait([
    for (final type in ItemType.values)
      () {
        final sources = fetchItemSourcesListProvider(
          id: null,
          reFresh: true,
          itemType: type,
        );
        ref.invalidate(sources);
        return ref.read(sources.future);
      }(),
  ]);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final repositories = ref.watch(allRepositoriesProvider);
    final unanswered = ref.watch(unansweredReposProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.manage_repositories),
        actions: [
          // iOS counts an empty action and shifts the title
          if (isDesktop || isTv) RefreshAction(onRefresh: _refresh),
          IconButton(
            tooltip: l10n.add_repository,
            onPressed: () => showAddRepoDialog(context),
            icon: const Icon(Symbols.add_rounded),
          ),
        ],
      ),
      body: repositories.isEmpty
          ? ShioriEmptyState(
              mood: ShioriMood.smiling,
              title: l10n.no_extension_repositories,
              message: l10n.repositories_note,
              actionLabel: l10n.add_repository,
              onAction: () => showAddRepoDialog(context),
            )
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: pageInsets(context),
                children: [
                  for (final repo in repositories)
                    _row(repo, answered: !unanswered.contains(repo.jsonUrl)),
                  const Divider(
                    indent: ShioriSpace.s16,
                    endIndent: ShioriSpace.s16,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: ShioriSpace.s16,
                      vertical: ShioriSpace.s8,
                    ),
                    child: Text(
                      l10n.repositories_note,
                      style: context.shiori.caption,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _row(Repo repo, {required bool answered}) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final isHidden = repo.hidden ?? false;
    final meta = tokens.text.meta.copyWith(color: tokens.color.fgMuted);
    return ListTile(
      titleAlignment: ListTileTitleAlignment.top,
      contentPadding: const EdgeInsetsDirectional.fromSTEB(
        ShioriSpace.s16,
        ShioriSpace.s8,
        ShioriSpace.s4,
        ShioriSpace.s8,
      ),
      leading: const SourceIcon(
        key: Key('repository-icon'),
        iconUrl: null,
        fallback: Symbols.inventory_2_rounded,
      ),
      title: Text(
        repositoryName(l10n, repo),
        style: tokens.text.row.copyWith(
          color: isHidden ? tokens.color.fgMuted : tokens.color.fg,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: ShioriSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: ShioriSpace.s4,
          children: [
            Text(
              (repo.jsonUrl ?? '').replaceFirst(RegExp(r'^https?://'), ''),
              textDirection: TextDirection.ltr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: meta,
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: repositoryBrings(
                      l10n,
                      ref.watch(repositoryContentsProvider(repo.jsonUrl)),
                    ),
                  ),
                  if (!answered)
                    TextSpan(
                      text: ' · ${l10n.repository_not_answering}',
                      style: TextStyle(color: tokens.color.error.foreground),
                    ),
                ],
              ),
              style: meta.copyWith(
                color: isHidden ? tokens.color.fgMuted : tokens.color.fg,
              ),
            ),
          ],
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isHidden)
            IconButton(
              tooltip: l10n.show_repository,
              onPressed: () => _setHidden(repo, false),
              icon: const Icon(Symbols.visibility_off_rounded),
            ),
          ShioriMenuButton(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            items: [
              ShioriMenuItem(
                label: isHidden ? l10n.show_repository : l10n.hide_repository,
                icon: isHidden
                    ? Symbols.visibility_rounded
                    : Symbols.visibility_off_rounded,
                onSelected: () => _setHidden(repo, !isHidden),
              ),
              if (repo.website != null)
                ShioriMenuItem(
                  label: l10n.open_in_browser,
                  icon: Symbols.open_in_new_rounded,
                  onSelected: () => _launchInBrowser(Uri.parse(repo.website!)),
                ),
              if (repo.jsonUrl != null)
                ShioriMenuItem(
                  label: MaterialLocalizations.of(context).copyButtonLabel,
                  icon: Symbols.content_copy_rounded,
                  onSelected: () =>
                      Clipboard.setData(ClipboardData(text: repo.jsonUrl!)),
                ),
              null,
              ShioriMenuItem(
                label: MaterialLocalizations.of(context).deleteButtonTooltip,
                icon: Symbols.delete_rounded,
                destructive: true,
                onSelected: () => _remove(repo),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _setHidden(Repo repo, bool hidden) {
    for (final type in ItemType.values) {
      final provider = extensionsRepoStateProvider(type);
      if (ref.read(provider).any((r) => isSameRepo(r, repo))) {
        ref.read(provider.notifier).setVisibility(repo, hidden);
      }
    }
  }

  Future<void> _remove(Repo repo) async {
    final l10n = context.l10n;
    final confirmed = await showShioriConfirm(
      context,
      title: l10n.remove_extensions_repo,
      message: repositoryName(l10n, repo),
      confirmLabel: l10n.remove,
      destructive: true,
    );
    if (confirmed && mounted) await removeRepository(ref, repo);
  }
}
