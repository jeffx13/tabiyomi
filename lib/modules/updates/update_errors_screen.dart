import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/browse/sourceless/missing_sources.dart';
import 'package:mangayomi/modules/library/widgets/library_update_runner.dart';
import 'package:mangayomi/modules/migration/mass_migration_preview_screen.dart';
import 'package:mangayomi/providers/installed_sources_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/sourceless_titles.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/utils/utils.dart' show sourceOf;
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

typedef _Failed = ({UpdateError error, Manga? manga});

enum _Fix { install, changeSource, openSite, retry }

class UpdateErrorsScreen extends ConsumerWidget {
  const UpdateErrorsScreen({this.kinds, super.key});

  final List<ItemType>? kinds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final errors = ref.watch(updateErrorsProvider);
    ref.watch(installedSourcesProvider);
    final failed = [
      for (final error in errors)
        if (mangaRepository.findById(error.mangaId) case final manga
            when kinds == null || (kinds!.contains(manga?.itemType)))
          (error: error, manga: manga),
    ];
    final groups = groupBy(
      failed,
      (f) => (
        _kind(f),
        f.manga?.source ?? '',
        f.manga?.itemType ?? ItemType.manga,
      ),
    ).entries.sortedBy<num>((group) => group.key.$1.index);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.update_errors),
        actions: [
          if (failed.isNotEmpty)
            ShioriMenuButton(
              tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
              items: [
                ShioriMenuItem(
                  label: l10n.retry_failed,
                  icon: Symbols.refresh_rounded,
                  onSelected: () => _retry(context, ref, failed),
                ),
                ShioriMenuItem(
                  label: l10n.clear_all,
                  icon: Symbols.clear_all_rounded,
                  onSelected: () =>
                      _clear(l10n, ref, [for (final f in failed) f.error]),
                ),
              ],
            ),
        ],
      ),
      body: failed.isEmpty
          ? ShioriEmptyState(
              mood: ShioriMood.asleep,
              title: l10n.no_update_errors,
            )
          : ListView(
              padding: pageBottomInsets(context),
              children: [
                for (final MapEntry(key: (kind, source, _), value: entries)
                    in groups)
                  ..._group(context, ref, kind, source, entries),
              ],
            ),
    );
  }

  static _Problem _kind(_Failed failed) {
    final (:error, :manga) = failed;
    if (manga != null && lacksSource(manga)) return _Problem.notInstalled;
    return _Problem.of(SourceProblem.values.asNameMap()[error.problem]);
  }

  void _retry(BuildContext context, WidgetRef ref, List<_Failed> failed) {
    final titles = [for (final f in failed) ?f.manga];
    if (titles.isEmpty) return;
    updateLibrary(
      context: context,
      mangaList: titles,
      kinds: {for (final title in titles) title.itemType},
    );
  }

  void _clear(AppLocalizations l10n, WidgetRef ref, List<UpdateError> errors) {
    final notifier = ref.read(updateErrorsProvider.notifier)
      ..clear({for (final error in errors) error.mangaId});
    botToast(
      l10n.update_errors_cleared,
      second: 5,
      tone: ShioriToastTone.success,
      actions: [
        ShioriToastAction(l10n.undo, () => notifier.merge(const [], errors)),
      ],
    );
  }

  Future<void> _open(WidgetRef ref, Future<Object?> page) async {
    final notifier = ref.read(updateErrorsProvider.notifier);
    await page;
    notifier.prune();
  }

  void _changeSource(BuildContext context, WidgetRef ref, List<Manga> titles) =>
      _open(ref, moveTitles(context, titles));

  Widget _fixButton(
    BuildContext context,
    WidgetRef ref,
    _Problem problem,
    List<_Failed> entries,
  ) {
    final l10n = context.l10n;
    final titles = [for (final f in entries) ?f.manga];
    final first = titles.firstOrNull;
    final offer = problem == _Problem.notInstalled && first != null
        ? offeredSourceOf(first)
        : null;
    final site = first == null ? null : sourceOf(first)?.baseUrl;
    final fix = switch (problem) {
      _Problem.notInstalled => offer != null ? _Fix.install : _Fix.changeSource,
      _Problem.empty ||
      _Problem.pageMissing ||
      _Problem.siteNotFound => _Fix.changeSource,
      _Problem.browserCheck ||
      _Problem.refused when (site ?? '').isNotEmpty => _Fix.openSite,
      _ => _Fix.retry,
    };
    if (fix == _Fix.install) {
      return InstallSourcesButton(
        sources: [offer!],
        label: l10n.install_the_source,
        icon: null,
        onDone: (all) {
          if (all && context.mounted) _retry(context, ref, entries);
        },
      );
    }
    return ShioriButton.secondary(
      label: switch (fix) {
        _Fix.changeSource => l10n.change_source,
        _Fix.openSite => l10n.site_check_open,
        _ => l10n.retry,
      },
      onPressed: switch (fix) {
        _Fix.changeSource when titles.isEmpty => null,
        _Fix.changeSource => () => _changeSource(context, ref, titles),
        _Fix.openSite => () async {
          await context.push(
            '/mangawebview',
            extra: {'url': site!, 'title': ''},
          );
          if (context.mounted) _retry(context, ref, entries);
        },
        _ => () => _retry(context, ref, entries),
      },
    );
  }

  List<Widget> _group(
    BuildContext context,
    WidgetRef ref,
    _Problem problem,
    String source,
    List<_Failed> entries,
  ) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final messages = entries.map((f) => f.error.error.trim()).toSet();
    final shared = messages.length == 1 ? messages.first : null;
    final words = problem.words(l10n) ?? shared;
    return [
      ShioriSectionHeader(
        title: source.isEmpty ? l10n.mass_migration_unknown_source : source,
        count: entries.length,
        overline: true,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          ShioriSpace.s16,
          0,
          ShioriSpace.s16,
          ShioriSpace.s4,
        ),
        child: OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          spacing: ShioriSpace.s12,
          overflowSpacing: ShioriSpace.s8,
          children: [
            Text(
              words ?? l10n.source_problem_extension,
              style: tokens.text.body.copyWith(color: tokens.color.fg),
            ),
            _fixButton(context, ref, problem, entries),
          ],
        ),
      ),
      for (final (:error, :manga) in entries)
        ShioriListRow(
          leading: ShioriThumbnail(child: _cover(context, ref, manga)),
          title: error.name,
          titleMaxLines: 2,
          subtitle: words == null ? error.error : null,
          onTap: manga == null
              ? null
              : () => _open(
                  ref,
                  context.push('/manga-reader/detail', extra: manga.id),
                ),
          trailing: ShioriMenuButton(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            items: [
              if (manga != null) ...[
                ShioriMenuItem(
                  label: l10n.retry,
                  icon: Symbols.refresh_rounded,
                  onSelected: () =>
                      _retry(context, ref, [(error: error, manga: manga)]),
                ),
                ShioriMenuItem(
                  label: l10n.change_source,
                  icon: Symbols.swap_horiz_rounded,
                  onSelected: () => _changeSource(context, ref, [manga]),
                ),
              ],
              ShioriMenuItem(
                label: l10n.dismiss,
                icon: Symbols.close_rounded,
                onSelected: () => ref
                    .read(updateErrorsProvider.notifier)
                    .remove(error.mangaId),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _cover(BuildContext context, WidgetRef ref, Manga? manga) {
    final placeholder = Icon(
      Symbols.image_rounded,
      color: context.shiori.color.fgMuted,
    );
    if (manga == null) return placeholder;
    return Image(
      image: resolveCoverImage(manga, ref, line: true),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}

enum _Problem {
  notInstalled(null),
  browserCheck(SourceProblem.browserCheck),
  refused(SourceProblem.refused),
  empty(SourceProblem.empty),
  pageMissing(SourceProblem.pageMissing),
  siteNotFound(SourceProblem.siteNotFound),
  siteDown(SourceProblem.siteDown),
  busy(SourceProblem.busy),
  timedOut(SourceProblem.timedOut),
  noConnection(SourceProblem.noConnection),
  other(null);

  const _Problem(this.source);

  final SourceProblem? source;

  static _Problem of(SourceProblem? problem) => values.firstWhere(
    (p) => p.source == problem && p != notInstalled,
    orElse: () => other,
  );

  String? words(AppLocalizations l10n) => switch (this) {
    notInstalled => l10n.source_not_installed,
    empty => null,
    _ => source?.text(l10n),
  };
}
