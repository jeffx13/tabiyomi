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
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/source_check.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/browse/show_extensions.dart';
import 'package:mangayomi/utils/web_view.dart';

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
      for (final source in unchecked)
        _QuietSource(key: ValueKey(source.id), source: source),
      for (final source in slow)
        _SlowSource(key: ValueKey(source.id), source: source),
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
      padding: EdgeInsetsDirectional.fromSTEB(
        ShioriSpace.s16,
        ShioriSpace.s8,
        check.running ? ShioriSpace.s16 : ShioriSpace.s4,
        ShioriSpace.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ShioriSpace.s12,
        children: [
          Row(
            spacing: ShioriSpace.s8,
            children: [
              Expanded(
                child: Column(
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
              ),
              check.running
                  ? ShioriButton.secondary(
                      label: l10n.source_check_stop,
                      icon: Symbols.stop_rounded,
                      onPressed: check.stop,
                    )
                  : IconButton(
                      tooltip: l10n.source_check_start,
                      icon: const Icon(Symbols.refresh_rounded),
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
    final said = result != null
        ? l10n.source_check_works
        : sourceCheck.asking.contains(source.id)
        ? l10n.source_check_asking
        : sourceCheck.running
        ? l10n.source_check_waiting
        : l10n.source_check_unchecked;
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
            Expanded(child: _About(source: source)),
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
            else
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

class _SlowSource extends StatelessWidget {
  const _SlowSource({super.key, required this.source});

  final Source source;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: tokens.density.minTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
        child: Row(
          spacing: ShioriSpace.s16,
          children: [
            SizedBox(
              width: SourceIcon.side,
              child: Icon(
                Symbols.hourglass_bottom_rounded,
                color: tokens.color.fgMuted,
              ),
            ),
            Expanded(
              child: Text(
                context.l10n.source_works_slowly(
                  source.name ?? '',
                  sourceCheck.results[source.id]!.took.inSeconds,
                ),
                style: tokens.text.row,
              ),
            ),
          ],
        ),
      ),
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
    final detail = [
      if (result.status case final status?) 'HTTP $status',
      ?result.detail,
    ].join('\n');
    void again() => sourceCheck.again(source);
    final ways =
        <({String short, String label, IconData icon, VoidCallback act})>[
          if (site && problem == SourceProblem.browserCheck)
            (
              short: l10n.open,
              label: l10n.site_check_open,
              icon: Symbols.shield_person_rounded,
              act: () => _openCheck(ref),
            ),
          if (hasUpdate(source))
            (
              short: l10n.update,
              label: l10n.update,
              icon: Symbols.system_update_alt_rounded,
              act: () => _update(context, ref),
            ),
          if (site && problem != SourceProblem.browserCheck)
            (
              short: l10n.open_site,
              label: l10n.source_check_open_web,
              icon: Symbols.public_rounded,
              act: () => _openPage(context, ref),
            ),
          if (titles > 0)
            (
              short: l10n.migrate,
              label: l10n.mass_migration_title,
              icon: Symbols.move_up_rounded,
              act: () {
                final left = mangaRepository.getFavoritesOf(source);
                if (left.isNotEmpty) moveTitles(context, left);
              },
            ),
          (
            short: l10n.source_check_start,
            label: l10n.source_check_start,
            icon: Symbols.refresh_rounded,
            act: again,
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
        children: [
          SourceIcon(iconUrl: source.iconUrl),
          const SizedBox(width: ShioriSpace.s16),
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: ShioriSpace.s4,
                children: [
                  _About(source: source, titles: titles),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '●  ',
                          style: TextStyle(
                            color: tokens.color.error.foreground,
                          ),
                        ),
                        TextSpan(text: problem.text(l10n)),
                      ],
                    ),
                    style: tokens.text.meta,
                    semanticsLabel: problem.text(l10n),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: ShioriSpace.s8),
          ValueListenableBuilder(
            valueListenable: extensionsInstalling,
            builder: (_, installing, _) =>
                asking || installing.containsKey(source.id)
                ? SizedBox.square(
                    dimension: tokens.density.minTarget,
                    child: Center(
                      child: SizedBox.square(
                        dimension: tokens.scaled(18),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: l10n.source_check_asking,
                        ),
                      ),
                    ),
                  )
                : ShioriButton(
                    variant: ShioriButtonVariant.secondary,
                    dense: true,
                    label: ways.first.short,
                    onPressed: ways.first.act,
                  ),
          ),
          ShioriMenuButton(
            tooltip: l10n.more,
            items: [
              for (final way in ways.skip(1))
                ShioriMenuItem(
                  label: way.label,
                  icon: way.icon,
                  onSelected: way.act,
                ),
              ShioriMenuItem(
                label: l10n.source_check_hide,
                icon: Symbols.visibility_off_rounded,
                onSelected: () => _hide(l10n),
              ),
              if (detail.isNotEmpty) ...[
                null,
                ShioriMenuItem(
                  label: l10n.details,
                  icon: Symbols.info_rounded,
                  onSelected: () => _showDetail(context, problem, detail),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  void _showDetail(
    BuildContext context,
    SourceProblem problem,
    String detail,
  ) => showDialog<void>(
    context: context,
    builder: (context) => ShioriDialog(
      title: source.name ?? '',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: ShioriSpace.s8,
        children: [
          Text(
            [
              problem.text(context.l10n),
              ?problem.advice(context.l10n),
            ].join('\n'),
          ),
          SelectableText(detail, style: context.shiori.caption),
        ],
      ),
      actions: [
        ShioriButton.quiet(
          label: context.l10n.close,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    ),
  );
}
