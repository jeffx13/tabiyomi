import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/discovery/library_titles.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/modules/tracker_library/tracker_library_card.dart';
import 'package:mangayomi/modules/tracker_library/tracker_library_section.dart';
import 'package:mangayomi/modules/widgets/cover_grid_skeleton.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';
import 'package:mangayomi/services/discovery/mangaupdates_discovery.dart';
import 'package:mangayomi/utils/constant.dart';

class TrackerShelves extends StatefulWidget {
  const TrackerShelves({
    super.key,
    required this.sections,
    required this.onRefresh,
    required this.keyPrefix,
    this.query = '',
  });

  final List<TrackLibrarySection> sections;
  final Future<void> Function() onRefresh;

  final String keyPrefix;

  final String query;

  @override
  State<TrackerShelves> createState() => _TrackerShelvesState();
}

class _TrackerShelvesState extends State<TrackerShelves> {
  final _failed = <String>{};

  final _again = <String, int>{};

  @override
  void didUpdateWidget(TrackerShelves oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keyPrefix != widget.keyPrefix) _failed.clear();
  }

  void _askAgain(int syncId) => setState(() {
    for (final section in widget.sections) {
      if (section.syncId == syncId && _failed.remove(section.name)) {
        _again.update(section.name, (times) => times + 1, ifAbsent: () => 1);
      }
    }
  });

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: widget.onRefresh,
    child: ListView.builder(
      itemCount: widget.sections.length,
      itemBuilder: (context, index) {
        final section = widget.sections[index];
        final name = section.name;
        return TrackerSectionScreen(
          key: ValueKey(
            '${widget.keyPrefix}-$name-${section.isSearch ? widget.query : ''}'
            '-${_again[name] ?? 0}',
          ),
          section: section,
          told: widget.sections
              .take(index)
              .any(
                (s) => s.syncId == section.syncId && _failed.contains(s.name),
              ),
          onFailed: () => setState(() => _failed.add(name)),
          onRetry: () => _askAgain(section.syncId),
        );
      },
    ),
  );
}

class TrackerSectionScreen extends StatefulWidget {
  const TrackerSectionScreen({
    super.key,
    required this.section,
    required this.told,
    required this.onFailed,
    required this.onRetry,
  });

  final TrackLibrarySection section;

  final bool told;

  final VoidCallback onFailed;
  final VoidCallback onRetry;

  @override
  State<TrackerSectionScreen> createState() => _TrackerSectionScreenState();
}

class _TrackerSectionScreenState extends State<TrackerSectionScreen>
    with AutomaticKeepAliveClientMixin {
  String _errorMessage = "";
  bool _isLoading = true;
  List<TrackSearch> _tracks = [];
  late StreamSubscription<List<Track>> _trackStreamSub;
  Map<int, Track> _trackIndex = {};
  int _fetchGeneration = 0;

  @override
  void initState() {
    super.initState();
    _fetchData();
    _subscribeToTracks();
  }

  void _subscribeToTracks() {
    _trackStreamSub = trackRepository
        .watchByItemTypeWithMangaId(widget.section.itemType)
        .listen((tracks) {
          if (mounted) {
            setState(() {
              _trackIndex = {
                for (final t in tracks)
                  if (t.mediaId != null && t.syncId == widget.section.syncId)
                    t.mediaId!: t,
              };
            });
            if (!widget.section.cache) _fetchData();
          }
        });
  }

  @override
  void dispose() {
    _trackStreamSub.cancel();
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.told && _errorMessage.isNotEmpty) return const SizedBox.shrink();
    final l10n = l10nLocalizations(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShioriSectionHeader(
          title: trackerShelfTitle(l10n, widget.section.name),
          overline: true,
          padding: const EdgeInsets.fromLTRB(
            ShioriSpace.s16,
            ShioriSpace.s16,
            ShioriSpace.s16,
            ShioriSpace.s8,
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: _errorMessage.isNotEmpty && !_isLoading
                ? 0
                : TrackerLibraryImageCard.heightOf(context),
          ),
          child: _shelf(l10n),
        ),
        const SizedBox(height: ShioriSpace.s8),
      ],
    );
  }

  Widget _shelf(AppLocalizations l10n) {
    if (_isLoading) {
      return ShioriLoadingRegion(
        label: l10n.loading,
        child: _row(
          12,
          (_) => CoverCardSkeleton(
            width: TrackerLibraryImageCard.widthOf(context),
            coverHeight: TrackerLibraryImageCard.coverHeightOf(context),
          ),
          const NeverScrollableScrollPhysics(),
        ),
      );
    }
    if (_errorMessage.isNotEmpty) {
      return _failed(l10n);
    }
    if (_tracks.isEmpty) {
      return ShioriEmptyState(
        mood: ShioriMood.searching,
        title: l10n.no_result,
        compact: true,
      );
    }
    final library = widget.section.marksLibrary ? LibraryTitles() : null;
    return _row(_tracks.length, (i) => _card(_tracks[i], library));
  }

  Widget _failed(AppLocalizations l10n) {
    final syncId = widget.section.syncId;
    final who = syncId == mangaUpdatesSyncId
        ? 'MangaUpdates'
        : trackInfos(syncId).$2;
    final said = switch (sourceProblem(_errorMessage)) {
      SourceProblem.siteDown ||
      SourceProblem.timedOut ||
      SourceProblem.noConnection ||
      SourceProblem.siteNotFound => l10n.failed_not_answering(who),
      _
          when _errorMessage.contains(
            RegExp(r'is unavailable: (answered )?HTTP \d+$'),
          ) =>
        l10n.failed_not_answering(who),
      _ => '$who: ${failureInWords(_errorMessage)}',
    };
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          ShioriSpace.s16,
          0,
          ShioriSpace.s8,
          0,
        ),
        child: Row(
          spacing: ShioriSpace.s8,
          children: [
            Expanded(
              child: Text(
                said,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: context.shiori.caption,
              ),
            ),
            ShioriButton.quiet(
              label: l10n.retry,
              onPressed: () {
                ServiceAvailability.forget();
                widget.onRetry();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    int count,
    Widget Function(int index) card, [
    ScrollPhysics? physics,
  ]) => SizedBox(
    height: TrackerLibraryImageCard.heightOf(context),
    child: ListView.builder(
      scrollDirection: Axis.horizontal,
      physics: physics,
      padding: const EdgeInsetsDirectional.only(
        start: ShioriSpace.s16,
        end: ShioriSpace.s16 - ShioriSpace.s12,
      ),
      itemCount: count,
      itemExtent: TrackerLibraryImageCard.widthOf(context) + ShioriSpace.s12,
      itemBuilder: (_, i) => Padding(
        padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s12),
        child: card(i),
      ),
    ),
  );

  Widget _card(TrackSearch track, LibraryTitles? library) {
    final held = library?.find(
      widget.section.itemType,
      ids: [if (track.mediaId case final id?) (widget.section.syncId, id)],
      names: [track.title],
    );
    final onTap = widget.section.onTap;
    return TrackerLibraryImageCard(
      track: track,
      itemType: widget.section.itemType,
      libraryTrack: library == null ? _trackIndex[track.mediaId] : null,
      inLibrary: held != null,
      onTap: held == null && onTap == null
          ? null
          : () async {
              if (held != null) {
                await context.push('/manga-reader/detail', extra: held);
              } else {
                await onTap!(context, track);
              }
              if (mounted) setState(() {});
            },
    );
  }

  Future<void> _fetchData() async {
    final section = widget.section;
    final key =
        section.cacheKey ??
        "${section.syncId}-${section.itemType.name}-${section.name}";
    final generation = ++_fetchGeneration;
    bool current() => mounted && generation == _fetchGeneration;
    var shown = false;
    try {
      if (!section.isSearch && section.cache) {
        final cached = await trackerLibraryCacheRepository.find(key);
        if (cached != null) {
          shown = true;
          if (current()) {
            setState(() {
              _errorMessage = "";
              _tracks = cached.tracks;
              _isLoading = false;
            });
          }
          final maxAge = section.maxAge;
          final savedAt = cached.savedAt;
          if (maxAge == null ||
              (savedAt != null &&
                  DateTime.now().difference(savedAt) < maxAge)) {
            return;
          }
        }
      }
      final tracks = await section.func() ?? [];
      if (current()) {
        setState(() {
          _errorMessage = "";
          _tracks = tracks;
          _isLoading = false;
        });
      }
      if (section.cache && !section.isSearch) {
        await trackerLibraryCacheRepository.put(key, tracks);
      }
    } catch (e) {
      if (current() && !shown) {
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
        widget.onFailed();
      }
    }
  }
}
