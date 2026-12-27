import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/sources/widgets/source_list_tile.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart'
    show libraryListDelay;
import 'package:mangayomi/modules/onboarding/providers/onboarding_state_provider.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/sourceless_titles.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/stream_throttle.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class CameBack {
  const CameBack({
    required this.title,
    this.summary,
    this.details = const [],
    this.byHand,
    this.rollBack,
    this.sources = true,
  });

  final String title;

  final String? summary;

  final List<String> details;

  final String? byHand;

  final Future<void> Function()? rollBack;

  final bool sources;
}

List<String> countedByKind(AppLocalizations l10n, Iterable<Manga> titles) {
  int count(ItemType type) => titles.where((t) => t.itemType == type).length;
  return [
    if (count(ItemType.manga) > 0) l10n.n_manga(count(ItemType.manga)),
    if (count(ItemType.anime) > 0) l10n.n_anime(count(ItemType.anime)),
    if (count(ItemType.novel) > 0) l10n.n_novels(count(ItemType.novel)),
  ];
}

String? titlesInWords(AppLocalizations l10n, Iterable<Manga> titles) =>
    switch (countedByKind(l10n, titles)) {
      [final a] => l10n.restored_one(a),
      [final a, final b] => l10n.restored_two(a, b),
      [final a, final b, final c] => l10n.restored_three(a, b, c),
      _ => null,
    };

enum _Closed { installed, rollBack }

Future<void> _addRepository() async {
  final page = navigatorKey.currentContext;
  if (page == null) return;
  await page.push('/SourceRepositories');
  if (page.mounted) await offerMissingSources(page);
}

Future<bool> offerMissingSources(BuildContext context, {CameBack? came}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final offers = came?.sources ?? true;
  final unread = {
    if (offers && container.read(allRepositoriesProvider).isNotEmpty)
      for (final group in sourcelessGroups())
        if (group.offer == null) group.itemType,
  };
  Future<void> read() async {
    for (final type in unread) {
      try {
        final list = fetchItemSourcesListProvider(
          reFresh: true,
          itemType: type,
        );
        container.invalidate(list);
        await container.read(list.future);
      } catch (e, stack) {
        recordError(e, stack: stack, source: 'missing sources');
      }
    }
  }

  if (came == null) {
    await read();
    if (missingSources().isEmpty) return false;
  }
  final at = context.mounted ? context : navigatorKey.currentContext;
  if (at == null || !at.mounted) return false;
  final reading = came == null || unread.isEmpty ? null : read();
  final closed = await showShioriSheet<_Closed>(
    at,
    title: came?.title ?? at.l10n.missing_sources_title,
    builder: (_) => _SourcesSheet(
      came: came,
      reading: reading,
      noRepository: container.read(allRepositoriesProvider).isEmpty,
      inWelcome: !container.read(onboardingCompletedStateProvider),
    ),
  );
  if (closed == _Closed.rollBack) await came!.rollBack!();
  if (closed == _Closed.installed || !offers) return true;
  Future<void> putOff() async {
    if (sourcelessGroups().isNotEmpty) await _putOff(true);
  }

  if (reading == null) {
    await putOff();
  } else {
    unawaited(reading.then((_) => putOff()));
  }
  return true;
}

Future<void> _putOff(bool value) =>
    settingsRepository.update((s) => s.missingSourcesPutOff = value);

class _SourcesSheet extends StatefulWidget {
  const _SourcesSheet({
    required this.came,
    required this.reading,
    required this.noRepository,
    required this.inWelcome,
  });

  final CameBack? came;

  final Future<void>? reading;
  final bool noRepository;
  final bool inWelcome;

  @override
  State<_SourcesSheet> createState() => _SourcesSheetState();
}

class _SourcesSheetState extends State<_SourcesSheet> {
  late bool _reading = widget.reading != null;
  late List<SourcelessGroup> _groups = _lacking();

  final _failed = <int, String>{};

  List<SourcelessGroup> _lacking() =>
      widget.came?.sources ?? true ? sourcelessGroups() : const [];

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.reading?.whenComplete(() {
        if (!mounted) return;
        setState(() {
          _reading = false;
          _groups = _lacking();
        });
      }),
    );
  }

  void _close([_Closed? how]) => Navigator.of(context).pop(how);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final came = widget.came;
    final missing = missingSources(_groups);
    final unoffered = _reading
        ? 0
        : _groups.where((g) => g.offer == null).map((g) => g.titles.length).sum;
    final wantsRepository =
        widget.noRepository && missing.isEmpty && unoffered > 0;
    final summary = came == null
        ? titlesInWords(l10n, [for (final m in missing) ...m.titles])
        : came.summary;
    final need = _reading || missing.isEmpty
        ? null
        : l10n.need_n_sources(missing.length);
    final details = came?.details ?? const <String>[];
    final body = tokens.text.body.copyWith(color: tokens.color.fgMuted);
    Widget aside(String text) => Padding(
      padding: const EdgeInsets.only(bottom: ShioriSpace.s16),
      child: Text(text, textAlign: TextAlign.center, style: tokens.caption),
    );
    final said = [
      if (details.isEmpty)
        [?summary, ?need].join(' ')
      else ...[
        ?summary,
        ...details,
        ?need,
      ],
    ].where((text) => text.isNotEmpty).join('\n\n');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        0,
        ShioriSpace.s16,
        ShioriSpace.s16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (said.isNotEmpty) Text(said, style: body),
          const SizedBox(height: ShioriSpace.s16),
          if (missing.isNotEmpty) ...[
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.max(
                  MediaQuery.sizeOf(context).height * 0.35,
                  tokens.density.rowHeight * 3,
                ),
              ),
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  for (final (:source, :titles) in missing)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      minTileHeight: tokens.density.rowHeight,
                      leading: SourceIcon(iconUrl: source.iconUrl),
                      title: Text(source.name ?? ''),
                      subtitle: Text.rich(
                        TextSpan(
                          text: [
                            source.itemType.localized(l10n),
                            if ((source.lang ?? '').isNotEmpty)
                              languageName(context, source.lang!.toLowerCase()),
                            l10n.sourceless_count(titles.length),
                          ].join(' · '),
                          children: [
                            if (_failed[source.id] case final reason?)
                              TextSpan(
                                text: '\n$reason',
                                style: TextStyle(
                                  color: tokens.color.error.foreground,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: ShioriSpace.s16),
          ],
          if (unoffered > 0 && !wantsRepository)
            aside(l10n.missing_sources_unoffered(unoffered)),
          if (came?.byHand case final byHand?) aside(byHand),
          if (_reading) ...[
            SizedBox(
              height: tokens.density.minTarget,
              child: const Center(child: ShioriLoading.inline()),
            ),
            const SizedBox(height: ShioriSpace.s8),
            ShioriButton.quiet(label: l10n.later, onPressed: _close),
          ] else if (missing.isNotEmpty) ...[
            InstallSourcesButton(
              sources: [for (final m in missing) m.source],
              label: missing.any((m) => _failed.containsKey(m.source.id))
                  ? l10n.retry_n_sources(missing.length)
                  : null,
              onFailed: (failed) => setState(() {
                _failed
                  ..clear()
                  ..addAll({
                    for (final (source, error) in failed)
                      source.id!: failureInWords(error),
                  });
              }),
              icon: null,
              expand: true,
              autofocus: isTv,
              onDone: (all) {
                if (!mounted) return;
                if (all) return _close(_Closed.installed);
                setState(() => _groups = _lacking());
              },
            ),
            const SizedBox(height: ShioriSpace.s8),
            ShioriButton.quiet(label: l10n.later, onPressed: _close),
          ] else ...[
            if (wantsRepository) ...[
              Text(l10n.sources_need_repository(unoffered), style: body),
              const SizedBox(height: ShioriSpace.s16),
            ],
            if (wantsRepository && !widget.inWelcome) ...[
              ShioriButton(
                label: l10n.add_repository,
                expand: true,
                autofocus: isTv,
                onPressed: () {
                  _close();
                  unawaited(_addRepository());
                },
              ),
              const SizedBox(height: ShioriSpace.s8),
              ShioriButton.quiet(label: l10n.later, onPressed: _close),
            ] else
              ShioriButton(
                label: l10n.ok,
                expand: true,
                autofocus: true,
                onPressed: _close,
              ),
          ],
          if (came?.rollBack != null) ...[
            const SizedBox(height: ShioriSpace.s8),
            ShioriButton.quiet(
              label: l10n.roll_back,
              onPressed: () => _close(_Closed.rollBack),
            ),
          ],
        ],
      ),
    );
  }
}

class InstallSourcesButton extends ConsumerStatefulWidget {
  const InstallSourcesButton({
    super.key,
    required this.sources,
    this.label,
    this.icon = Symbols.download_rounded,
    this.expand = false,
    this.quiet = false,
    this.autofocus = false,
    this.onDone,
    this.onFailed,
  });

  final List<Source> sources;

  final ValueChanged<List<(Source, Object)>>? onFailed;

  final String? label;
  final IconData? icon;
  final bool expand;

  final bool quiet;
  final bool autofocus;

  final ValueChanged<bool>? onDone;

  @override
  ConsumerState<InstallSourcesButton> createState() =>
      _InstallSourcesButtonState();
}

class _InstallSourcesButtonState extends ConsumerState<InstallSourcesButton> {
  (int, int)? _at;

  Future<void> _install() async {
    final sources = [...widget.sources];
    final onDone = widget.onDone;
    setState(() => _at = (0, sources.length));
    final failed = await installSources(
      sources,
      androidProxyServer: ref.read(androidProxyServerStateProvider),
      onStart: (place) {
        if (mounted) setState(() => _at = (place, sources.length));
      },
    );
    final onFailed = mounted ? widget.onFailed : null;
    for (final (_, error, stack) in failed) {
      if (onFailed == null) {
        toastError(error, stack: stack, source: 'install missing sources');
      } else {
        recordError(error, stack: stack, source: 'install missing sources');
      }
    }
    onFailed?.call([for (final (source, error, _) in failed) (source, error)]);
    if (failed.isEmpty && sources.length > 1) {
      final context = navigatorKey.currentContext;
      if (context != null && context.mounted) {
        botToast(context.l10n.sources_installed(sources.length));
      }
    }
    if (mounted) setState(() => _at = null);
    onDone?.call(failed.isEmpty);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = switch (_at) {
      (_, 1) => l10n.sourceless_installing,
      (final place, final count) => l10n.installing_n_of(place + 1, count),
      null => widget.label ?? l10n.install_n_sources(widget.sources.length),
    };
    return ShioriButton(
      label: label,
      icon: widget.icon,
      variant: widget.quiet
          ? ShioriButtonVariant.quiet
          : ShioriButtonVariant.primary,
      expand: widget.expand,
      autofocus: widget.autofocus,
      onPressed: _at == null ? _install : null,
    );
  }
}

final missingSourcesProvider =
    Provider.autoDispose<({List<MissingSource> offered, bool any})>((ref) {
      // Reading a chapter also writes the title, so compare only these fields
      String titles() => mangaRepository
          .getFavorites()
          .map((m) => '${m.id}:${m.sourceId}:${m.source}:${m.lang}')
          .join();
      var before = titles();
      final changes = [
        throttleLatest(mangaRepository.watchLazy(), libraryListDelay).listen((
          _,
        ) {
          final now = titles();
          if (now == before) return;
          before = now;
          ref.invalidateSelf();
        }),
        throttleLatest(
          sourceRepository.watchLazy(),
          libraryListDelay,
        ).listen((_) => ref.invalidateSelf()),
      ];
      ref.onDispose(() {
        for (final change in changes) {
          change.cancel();
        }
      });
      final groups = sourcelessGroups();
      return (offered: missingSources(groups), any: groups.isNotEmpty);
    });

class MissingSourcesLine extends ConsumerStatefulWidget {
  const MissingSourcesLine({super.key});

  @override
  ConsumerState<MissingSourcesLine> createState() => _MissingSourcesLineState();
}

class _MissingSourcesLineState extends ConsumerState<MissingSourcesLine> {
  final Stream<Settings> _settings = settingsRepository.watch();

  @override
  Widget build(BuildContext context) => StreamBuilder(
    initialData: settingsRepository.currentOrNull,
    stream: _settings,
    // Keep listening: this stream can only be listened to once
    builder: (context, settings) => settings.data?.missingSourcesPutOff == true
        ? Consumer(builder: (context, ref, _) => _line(context, ref))
        : const SizedBox.shrink(),
  );

  Widget _line(BuildContext context, WidgetRef ref) {
    final (offered: missing, :any) = ref.watch(missingSourcesProvider);
    if (missing.isEmpty) {
      if (!any) unawaited(_putOff(false));
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final tokens = context.shiori;
    final waiting = missing.map((m) => m.titles.length).sum;
    final sentences =
        '${l10n.missing_sources_count(missing.length)}\n'
        '${l10n.missing_sources_waiting(waiting)}';
    final style = tokens.text.body.copyWith(color: tokens.color.fg);
    final buttons = [
      InstallSourcesButton(
        sources: [for (final m in missing) m.source],
        label: l10n.install,
        icon: null,
        quiet: true,
      ),
      IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        icon: const Icon(Symbols.close_rounded),
        onPressed: () => unawaited(_putOff(false)),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16,
        vertical: ShioriSpace.s4,
      ),
      child: Material(
        color: tokens.color.ink1,
        borderRadius: BorderRadius.circular(ShioriShape.card),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(
            start: ShioriSpace.s12,
            top: ShioriSpace.s4,
            bottom: ShioriSpace.s4,
          ),
          child: LayoutBuilder(
            builder: (context, room) {
              const icon = 24 + ShioriSpace.s12;
              final install = _measured(context, l10n.install, tokens.text.row);
              final buttonsWide =
                  install.width +
                  2 * ShioriSpace.s16 +
                  tokens.density.minTarget;
              final beside = !_measured(
                context,
                sentences,
                style,
                room.maxWidth - icon - buttonsWide,
              ).didExceedMaxLines;
              return Column(
                children: [
                  Row(
                    children: [
                      const Icon(Symbols.extension_rounded),
                      const SizedBox(width: ShioriSpace.s12),
                      Expanded(child: Text(sentences, style: style)),
                      if (beside) ...buttons,
                    ],
                  ),
                  if (!beside)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: buttons,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

TextPainter _measured(
  BuildContext context,
  String text,
  TextStyle style, [
  double width = double.infinity,
]) => TextPainter(
  text: TextSpan(
    text: text,
    style: DefaultTextStyle.of(context).style.merge(style),
  ),
  maxLines: 2,
  textDirection: Directionality.of(context),
  textScaler: MediaQuery.textScalerOf(context),
)..layout(maxWidth: math.max(0, width));
