import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/modules/library/library_search.dart';
import 'package:mangayomi/modules/title/counting.dart';
import 'package:mangayomi/modules/title/detail_overflow_actions.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/title/widgets/creator_names.dart';
import 'package:mangayomi/modules/title/widgets/detail_genre_chip.dart';
import 'package:mangayomi/modules/title/widgets/detail_header_action.dart';
import 'package:mangayomi/modules/title/widgets/edit_local_archive_dialog.dart';
import 'package:mangayomi/modules/title/widgets/manga_cover_viewer.dart';
import 'package:mangayomi/modules/title/widgets/read_action.dart';
import 'package:mangayomi/modules/title/widgets/synopsis.dart';
import 'package:mangayomi/modules/title/widgets/tracking_menu.dart';
import 'package:mangayomi/modules/title/widgets/words_beside_cover.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/modules/widgets/cover_hero.dart';
import 'package:mangayomi/modules/widgets/tracker_logo.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/cover_picture.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

typedef TitleWords = ({Widget state, Widget? trouble, Widget release});

class MangaInfoHeader extends ConsumerStatefulWidget {
  final Manga manga;
  final bool isLocalArchive;
  final TitleWords words;
  final Widget action;

  const MangaInfoHeader({
    super.key,
    required this.manga,
    required this.isLocalArchive,
    required this.words,
    required this.action,
  });

  @override
  ConsumerState<MangaInfoHeader> createState() => _MangaInfoHeaderState();
}

class _MangaInfoHeaderState extends ConsumerState<MangaInfoHeader>
    with AutomaticKeepAliveClientMixin {
  late final _tracks = trackRepository.watchByMangaId(widget.manga.id!);
  bool _expanded = false;
  bool _allGenres = false;

  int _genresShown(BuildContext context) =>
      _allGenres || _expanded || context.isTablet
      ? widget.manga.genre!.length
      : math.min(6, widget.manga.genre!.length);

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = l10nLocalizations(context)!;
    final ink = context.shiori.color.ink0;
    final selecting = ref.watch(isLongPressedStateProvider);
    final genres = widget.manga.genre ?? const [];
    Widget off(Widget child) =>
        OffWhileSelecting(selecting: selecting, child: child);
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 300,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [ink.withValues(alpha: 0.05), ink],
                stops: const [0, .3],
              ),
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            off(_coverAndNames()),
            off(ReadActionButton(manga: widget.manga)),
            ColoredBox(
              color: ink,
              child: off(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _actions(),
                    if (widget.manga.description != null)
                      Padding(
                        padding: const EdgeInsets.all(ShioriSpace.s8),
                        child: _description(),
                      ),
                    if (genres.isNotEmpty)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: ShioriSpace.s16,
                          end: ShioriSpace.s12,
                        ),
                        child: Wrap(
                          children: [
                            for (var i = 0; i < _genresShown(context); i++)
                              _genreChip(i, l10n),
                            if (_genresShown(context) < genres.length)
                              DetailMoreGenresChip(
                                label:
                                    '+${genres.length - _genresShown(context)}',
                                onTap: () => setState(() => _allGenres = true),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _coverAndNames() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _coverCard(),
      Expanded(
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 100 / coverAspect),
            child: _titles(),
          ),
        ),
      ),
    ],
  );

  Widget _description() => DefaultTextStyle.merge(
    style: context.shiori.text.body.copyWith(color: context.shiori.color.fg),
    child: TitleSynopsis(
      key: ValueKey(widget.manga.id),
      manga: widget.manga,
      onExpanded: (value) => setState(() => _expanded = value),
    ),
  );

  Widget _genreChip(int index, AppLocalizations l10n) {
    return DetailGenreChip(
      label: widget.manga.genre![index],
      libraryLabel: l10n.genre_search_library,
      sourceLabel: l10n.genre_search_source,
      onSelected: (value) => _selectGenre(index, value, l10n),
    );
  }

  void _selectGenre(int index, int value, AppLocalizations l10n) {
    final genre = widget.manga.genre![index];
    final inLibrary = value == 0;
    final source = sourceOf(widget.manga, installedOnly: false);
    if (!inLibrary && source == null) {
      botToast(l10n.source_not_installed_named(widget.manga.source ?? ''));
      return;
    }
    // Clear the selection, or the next page keeps its bars
    ref.read(isLongPressedStateProvider.notifier).update(false);
    ref.read(chaptersListStateProvider.notifier).clear();
    inLibrary
        ? context.push(
            '/librarySearch',
            extra: (widget.manga.itemType, LibrarySearch(genre)),
          )
        : context.push('/mangaHomeGenre', extra: (source, genre));
  }

  ImageProvider _fullCover() => widget.manga.customCoverImage != null
      ? MemoryImage(widget.manga.customCoverImage as Uint8List) as ImageProvider
      : fullCover(
          widget.manga,
          headers: widget.manga.isLocalArchive!
              ? null
              : ref.read(
                  headersProvider(
                    source: widget.manga.source!,
                    lang: widget.manga.lang!,
                    sourceId: widget.manga.sourceId,
                  ),
                ),
        );

  Widget _coverCard() {
    final flight = CoverFlightScope.of(context);
    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(ShioriShape.cover),
      child: ColoredBox(
        color: context.shiori.color.ink2,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (flight?.image case final tapped?) RetriedCover(tapped),
            RetriedCover(resolveCoverImage(widget.manga, ref)),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        0,
        ShioriSpace.s16,
        ShioriSpace.s8,
      ),
      child: Semantics(
        button: true,
        label: widget.manga.name,
        child: SizedBox(
          width: 100,
          height: 100 / coverAspect,
          child: Stack(
            fit: StackFit.expand,
            children: [
              flight == null || ShioriMotion.reducedOf(context)
                  ? cover
                  : Hero(
                      tag: flight.tag,
                      transitionOnUserGestures: true,
                      flightShuttleBuilder: coverShuttle,
                      child: cover,
                    ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(ShioriShape.cover),
                  focusColor: context.shiori.color.accent.withValues(
                    alpha: Alphas.accentTint,
                  ),
                  splashFactory: NoSplash.splashFactory,
                  highlightColor: Colors.transparent,
                  hoverColor: Colors.transparent,
                  onTap: () => _openImage(_fullCover()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _copyName() async {
    final name = widget.manga.name;
    if (name == null || name.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: name));
    if (mounted) botToast(context.l10n.error_reports_copied, second: 2);
  }

  Widget _titles() => WordsBesideCover(
    names: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(ShioriShape.badge),
          onTap: () {
            final name = widget.manga.name;
            if (name != null && name.trim().isNotEmpty) {
              context.push(
                '/globalSearch',
                extra: (withoutDub(name), widget.manga.itemType),
              );
            }
          },
          onLongPress: _copyName,
          onSecondaryTap: _copyName,
          child: WholeText.name(
            widget.manga.name!,
            maxLines: 4,
            style: context.shiori.text.seriesTitle.copyWith(
              color: context.shiori.color.fg,
            ),
          ),
        ),
        CreatorNames(manga: widget.manga),
      ],
    ),
    state: widget.words.state,
    trouble: widget.words.trouble,
    release: widget.words.release,
  );

  Widget _actions() {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: widget.action),
          Expanded(child: _tracking()),
          Expanded(
            child: DetailHeaderAction(
              icon: Symbols.hub_rounded,
              label: l10n.related_titles,
              onPressed: () => context.push('/related', extra: widget.manga.id),
            ),
          ),
          Expanded(
            child: widget.isLocalArchive
                ? DetailHeaderAction(
                    icon: Symbols.edit_rounded,
                    label: l10n.edit,
                    onPressed: () => showEditLocalArchiveDialog(
                      context,
                      manga: widget.manga,
                      l10n: l10n,
                    ),
                  )
                : DetailHeaderAction(
                    icon: Symbols.public_rounded,
                    label: l10n.website,
                    onPressed: () => openTitleWebsite(context, widget.manga),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _tracking() {
    return StreamBuilder(
      stream: _tracks,
      builder: (context, snapshot) {
        final l10n = context.l10n;
        final tracks = snapshot.data ?? const <Track>[];
        final tracked = tracks.isNotEmpty;
        final trackers = {for (final track in tracks) ?track.syncId};
        final counted = countedEntries(widget.manga, tracks);
        return DetailHeaderAction(
          icon: Symbols.sync_rounded,
          marks: [
            for (final syncId in trackers.take(3))
              TrackerLogo.round(
                syncId: syncId,
                size: DetailHeaderAction.iconSize,
              ),
          ],
          figure: countedFigure(counted),
          active: tracked,
          label: !tracked
              ? l10n.tracking
              : trackers.length == 1
              ? trackerName(l10n, trackers.single)
              : l10n.n_tracker(trackers.length),
          onPressed: _openTracking,
          onLongPress: counted.isEmpty
              ? null
              : () => countOneMore(
                  ProviderScope.containerOf(context, listen: false),
                  widget.manga.itemType,
                  counted,
                ),
        );
      },
    );
  }

  void _openImage(ImageProvider imageProvider) {
    showMangaCoverViewer(
      context,
      manga: widget.manga,
      imageProvider: imageProvider,
    );
  }

  void _openTracking() {
    final entries = trackRepository.getAllPreferences();
    if (entries.isEmpty) {
      context.push('/track');
      return;
    }
    openTrackingMenu(context: context, manga: widget.manga, entries: entries);
  }
}
