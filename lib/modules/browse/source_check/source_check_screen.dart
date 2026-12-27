import 'package:material_ui/material_ui.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/migration/mass_migration_preview_screen.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/extension/widgets/update_extension.dart';
import 'package:mangayomi/modules/browse/sources/widgets/source_list_tile.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/widgets/fold_row.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/local_books/local_titles.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/services/get_source_baseurl.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/source_check.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/browse/show_extensions.dart';

class SourceCheckScreen extends ConsumerStatefulWidget {
  const SourceCheckScreen({super.key});

  @override
  ConsumerState<SourceCheckScreen> createState() => _SourceCheckScreenState();
}

class _SourceCheckScreenState extends ConsumerState<SourceCheckScreen> {
  final check = sourceCheck;
  final installed = sourceRepository.watchInstalled();

  bool? _workingOpen;

  @override
  void initState() {
    super.initState();
    check.load();
  }

  List<Source> _checkable(List<Source> sources) {
    final showNsfw = ref.read(showNSFWStateProvider);
    final hidden = ref.read(hideItemsStateProvider);
    return sources
        .where(
          (s) =>
              (s.isAdded ?? false) &&
              (s.isActive ?? true) &&
              sourceRunsHere(s) &&
              (showNsfw || !(s.isNsfw ?? false)) &&
              !hidden.contains(libraryRouteFor(s.itemType)) &&
              !isLocalSource(s),
        )
        .sortedBy((s) => (s.name ?? '').toLowerCase());
  }

  List<Widget> _rows(BuildContext context, List<Source> sources) {
    if (check.running) {
      final place = {for (final (i, id) in check.order.indexed) id: i};
      return [
        for (final source in sources.sortedBy<num>(
          (s) => place[s.id] ?? check.order.length,
        ))
          check.results[source.id]?.problem == null
              ? _QuietSource(key: ValueKey(source.id), source: source)
              : _FailedSource(key: ValueKey(source.id), source: source),
      ];
    }
    final failed = [
      for (final source in sources)
        if (check.results[source.id]?.problem != null)
          (source, mangaRepository.getFavoritesOf(source).length),
    ].sortedBy<num>((row) => -row.$2);
    final quiet = sources
        .where((s) => check.results[s.id]?.problem == null)
        .sortedBy<num>((s) => -(check.results[s.id]?.took.inMilliseconds ?? 0));
    final (slow, others) = (
      quiet.where((s) => check.results[s.id]?.slow ?? false),
      quiet.where((s) => !(check.results[s.id]?.slow ?? false)),
    );
    final unchecked = others.where((s) => check.results[s.id] == null);
    final working = others.where((s) => check.results[s.id] != null);
    final open = _workingOpen ?? failed.isEmpty;
    return [
      for (final (source, _) in failed)
        _FailedSource(key: ValueKey(source.id), source: source),
      for (final source in [...slow, ...unchecked])
        _QuietSource(key: ValueKey(source.id), source: source),
      if (working.isNotEmpty)
        FoldRow(
          title: context.l10n.source_check_working(working.length),
          open: open,
          onTap: () => setState(() => _workingOpen = !open),
        ),
      if (open)
        for (final source in working)
          _QuietSource(key: ValueKey(source.id), source: source),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(showNSFWStateProvider);
    ref.watch(hideItemsStateProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.source_check_title)),
      body: ListenableBuilder(
        listenable: check,
        builder: (context, _) => StreamBuilder(
          stream: installed,
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const SizedBox.shrink();
            final sources = _checkable(snapshot.data!);
            if (sources.isEmpty) {
              final hidden = snapshot.data!
                  .where((s) => !(s.isActive ?? true) && sourceRunsHere(s))
                  .firstOrNull;
              return ShioriEmptyState(
                mood: ShioriMood.smiling,
                title: hidden == null
                    ? context.l10n.no_sources_installed
                    : context.l10n.sources_all_hidden,
                actionLabel: hidden == null
                    ? context.l10n.show_extensions
                    : context.l10n.filter,
                onAction: hidden == null
                    ? () => showExtensionsPage(ref, context, ItemType.manga)
                    : () =>
                          context.push('/sourceFilter', extra: hidden.itemType),
              );
            }
            if (check.lastRun == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) check.start(sources);
              });
              return const SizedBox.shrink();
            }
            final rows = _rows(context, sources);
            return ListView.builder(
              padding: pageInsets(context),
              itemCount: rows.length + 1,
              itemBuilder: (context, i) =>
                  i == 0 ? _header(context, sources) : rows[i - 1],
            );
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context, List<Source> sources) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final answered = check.results.length;
    final attention = sources
        .where((s) => check.results[s.id]?.problem != null)
        .length;
    final lastRun = check.lastRun;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        ShioriSpace.s8,
        ShioriSpace.s16,
        ShioriSpace.s16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ShioriSpace.s12,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: ShioriSpace.s8,
            runSpacing: ShioriSpace.s8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: ShioriSpace.s4,
                children: [
                  Text(
                    check.running
                        ? l10n.source_check_progress(answered, check.total)
                        : l10n.source_check_attention(attention),
                    style: tokens.text.row.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (lastRun != null && !check.running)
                    Text(
                      l10n.source_check_last(
                        dateWithHour(
                          '${lastRun.millisecondsSinceEpoch}',
                          ref: ref,
                          context: context,
                        ),
                      ),
                      style: tokens.caption,
                    ),
                ],
              ),
              check.running
                  ? ShioriButton.secondary(
                      label: l10n.source_check_stop,
                      icon: Symbols.stop_rounded,
                      onPressed: check.stop,
                    )
                  : ShioriButton.secondary(
                      label: l10n.source_check_start,
                      icon: Symbols.refresh_rounded,
                      onPressed: () => check.start(sources),
                    ),
            ],
          ),
          if (check.running)
            ShioriProgressBar(
              value: check.total == 0 ? null : answered / check.total,
            ),
        ],
      ),
    );
  }
}

class _About extends StatelessWidget {
  const _About({required this.source, this.titles = 0});

  final Source source;
  final int titles;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ShioriSpace.s4,
      children: [
        Text(source.name ?? '', style: tokens.text.row),
        Text(
          [
            languageName(context, (source.lang ?? '').toLowerCase()),
            source.itemType.localized(l10n),
            if (titles > 0) l10n.sourceless_count(titles),
          ].join(' · '),
          style: tokens.caption,
        ),
      ],
    );
  }
}

class _QuietSource extends StatelessWidget {
  const _QuietSource({super.key, required this.source});

  final Source source;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final result = sourceCheck.results[source.id];
    final slow = result?.slow ?? false;
    final said = result == null
        ? sourceCheck.asking.contains(source.id)
              ? l10n.source_check_asking
              : sourceCheck.running
              ? l10n.source_check_waiting
              : l10n.source_check_unchecked
        : slow
        ? l10n.source_check_slow(result.took.inSeconds)
        : l10n.source_check_works;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ShioriSpace.s16,
          vertical: ShioriSpace.s8,
        ),
        child: Row(
          spacing: ShioriSpace.s16,
          children: [
            SourceIcon(iconUrl: source.iconUrl),
            Expanded(
              child: slow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: ShioriSpace.s4,
                      children: [
                        _About(source: source),
                        _Said(
                          said,
                          icon: Symbols.hourglass_bottom_rounded,
                          color: tokens.color.fgMuted,
                        ),
                      ],
                    )
                  : _About(source: source),
            ),
            if (sourceCheck.asking.contains(source.id))
              SizedBox.square(
                dimension: tokens.scaled(18),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: said,
                ),
              )
            else if (result == null)
              Text(said, style: tokens.caption)
            else if (!slow)
              Text(
                l10n.seconds_short(
                  (result.took.inMilliseconds / 100).round() / 10,
                ),
                style: tokens.caption,
                semanticsLabel: said,
              ),
          ],
        ),
      ),
    );
  }
}

class _Said extends StatelessWidget {
  const _Said(this.words, {required this.icon, required this.color});

  final String words;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return Row(
      spacing: ShioriSpace.s8,
      children: [
        Icon(icon, size: tokens.scaled(18), color: color),
        Expanded(child: Text(words, style: tokens.text.meta)),
      ],
    );
  }
}

class _FailedSource extends ConsumerWidget {
  const _FailedSource({super.key, required this.source});

  final Source source;

  Future<void> _openCheck(WidgetRef ref) async {
    final String url =
        sourceCheck.results[source.id]?.check ??
        ref.read(sourceBaseUrlProvider(source: source));
    if (await siteChecks.open(url)) await sourceCheck.again(source);
  }

  Future<void> _openPage(BuildContext context, WidgetRef ref) async {
    final url = ref.read(sourceBaseUrlProvider(source: source));
    await context.push('/mangawebview', extra: {'url': url, 'title': ''});
    await sourceCheck.again(source);
  }

  Future<void> _update(BuildContext context, WidgetRef ref) async {
    if (!await updateSource(context, ref, source)) return;
    await sourceCheck.again(sourceRepository.getById(source.id!) ?? source);
  }

  void _hide(AppLocalizations l10n) {
    void hide(bool hidden) =>
        sourceRepository.change([source], (s) => s.isActive = !hidden);
    hide(true);
    botToast(
      l10n.source_hidden(source.name ?? ''),
      actions: [ShioriToastAction(l10n.undo, () => hide(false))],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final result = sourceCheck.results[source.id]!;
    final problem = result.problem!;
    final asking = sourceCheck.asking.contains(source.id);
    final titles = mangaRepository.getFavoritesOf(source).length;
    final site =
        hasWebView &&
        problem != SourceProblem.siteNotFound &&
        (source.baseUrl ?? '').isNotEmpty;
    final detail = problem == SourceProblem.extension ? result.detail : null;
    final actions = <(String, VoidCallback)>[
      if (site && problem == SourceProblem.browserCheck)
        (l10n.site_check_open, () => _openCheck(ref)),
      if (hasUpdate(source)) (l10n.update, () => _update(context, ref)),
      if (site && problem != SourceProblem.browserCheck)
        (l10n.source_check_open_web, () => _openPage(context, ref)),
      if (titles > 0)
        (
          l10n.mass_migration_title,
          () {
            final left = mangaRepository.getFavoritesOf(source);
            if (left.isNotEmpty) moveTitles(context, left);
          },
        ),
    ];
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        ShioriSpace.s16,
        ShioriSpace.s8,
        ShioriSpace.s4,
        ShioriSpace.s8,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: ShioriSpace.s16,
        children: [
          SourceIcon(iconUrl: source.iconUrl),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: ShioriSpace.s4,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: MergeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: ShioriSpace.s4,
                          children: [
                            _About(source: source, titles: titles),
                            _Said(
                              [
                                problem.text(l10n),
                                if (result.status case final status?
                                    when problem !=
                                            SourceProblem.browserCheck &&
                                        problem != SourceProblem.busy)
                                  '($status)',
                              ].join(' '),
                              icon: Symbols.error_rounded,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.source_check_hide,
                      icon: const Icon(Symbols.visibility_off_rounded),
                      onPressed: () => _hide(l10n),
                    ),
                    SizedBox.square(
                      dimension: tokens.density.minTarget,
                      child: ValueListenableBuilder(
                        valueListenable: extensionsInstalling,
                        builder: (_, installing, _) =>
                            asking || installing.containsKey(source.id)
                            ? Center(
                                child: SizedBox.square(
                                  dimension: tokens.scaled(18),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    semanticsLabel: l10n.source_check_asking,
                                  ),
                                ),
                              )
                            : IconButton(
                                tooltip: l10n.source_check_start,
                                icon: const Icon(Symbols.refresh_rounded),
                                onPressed: () => sourceCheck.again(source),
                              ),
                      ),
                    ),
                  ],
                ),
                if (detail != null)
                  Text(
                    detail,
                    style: tokens.caption,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (actions.isNotEmpty)
                  ShioriChips(
                    children: [
                      for (final (i, (label, onPressed)) in actions.indexed)
                        _Action(label, helps: i == 0, onPressed: onPressed),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.label, {this.helps = false, required this.onPressed});

  final String label;
  final bool helps;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final color = tokens.color;
    return ActionChip(
      label: Text(label),
      labelStyle: tokens.text.meta.copyWith(
        color: color.fg,
        fontWeight: helps ? FontWeight.w700 : null,
      ),
      labelPadding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s4),
      backgroundColor: helps ? color.fg.withValues(alpha: Alphas.tint) : null,
      side: helps ? BorderSide.none : null,
      onPressed: onPressed,
    );
  }
}
