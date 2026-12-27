import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/modules/browse/sources/widgets/source_list_tile.dart';
import 'package:mangayomi/modules/source/manga_home_screen.dart';
import 'package:mangayomi/modules/title/widgets/manga_image_card_widget.dart';
import 'package:mangayomi/modules/widgets/cover_grid_skeleton.dart';
import 'package:mangayomi/modules/widgets/global_search_result_card.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/fetch_gate.dart';
import 'package:mangayomi/services/get_popular.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/search.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/retry_when_online.dart';

typedef SourceNothing = ({String reason, bool failed});

class SourceSearchRow extends ConsumerStatefulWidget {
  final String query;

  final Source source;

  final FetchGate fetchGate;

  final void Function(SourceNothing? nothing) onAnswer;

  final Listenable retry;

  final VoidCallback onAskedAgain;

  final TrackSearch? found;

  final Future<String> Function()? ownQuery;

  const SourceSearchRow({
    super.key,
    required this.query,
    required this.source,
    required this.fetchGate,
    required this.onAnswer,
    required this.retry,
    required this.onAskedAgain,
    this.found,
    this.ownQuery,
  });

  @override
  ConsumerState<SourceSearchRow> createState() => _SourceSearchRowState();
}

class _SourceSearchRowState extends ConsumerState<SourceSearchRow> {
  @override
  void initState() {
    super.initState();
    widget.retry.addListener(_retry);
    _init();
  }

  @override
  void dispose() {
    widget.retry.removeListener(_retry);
    super.dispose();
  }

  void _retry() {
    if (_error != null && !_isLoading) _again();
  }

  void _again() {
    setState(() => _isLoading = true);
    widget.onAskedAgain();
    _init();
  }

  Object? _error;
  bool _isLoading = true;
  MPages? pages;
  late String _query = widget.query;
  Future<void> _init() async {
    if (widget.ownQuery case final ask?) {
      _query = await ask();
      if (!mounted) return;
    }
    final release = await widget.fetchGate.acquire();
    if (!mounted) {
      release();
      return;
    }
    try {
      _error = null;
      pages = _query.trim().isEmpty
          ? await ref.read(
              getPopularProvider(source: widget.source, page: 1).future,
            )
          : await ref.read(
              searchProvider(
                source: widget.source,
                page: 1,
                query: _query,
                filterList: const [],
              ).future,
            );
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _isLoading = false;
        });
      }
    } finally {
      release();
    }
  }

  Widget _result(BuildContext context, MManga manga) {
    void open({bool add = false}) => pushToMangaReaderDetail(
      ref: ref,
      context: context,
      getManga: manga,
      lang: widget.source.lang!,
      itemType: widget.source.itemType,
      useMaterialRoute: !add,
      source: widget.source.name!,
      sourceId: widget.source.id,
      addToFavourite: add,
      found: widget.found,
    );
    return GlobalSearchResultCard(
      manga: manga,
      source: widget.source,
      lines: 1,
      width: _cover.width,
      height: _cover.height,
      padding: _around,
      onActivate: open,
      onLongPress: () => open(add: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = l10nLocalizations(context)!;

    final error = _error;
    final hasResults = error == null && (pages?.list.isNotEmpty ?? false);
    final collapsed = !_isLoading && !hasResults;

    if (!_isLoading && hasResults) widget.onAnswer(null);
    if (collapsed) {
      widget.onAnswer((
        reason: switch (sourceProblem(error)) {
          _ when error == null => l10n.no_result,
          SourceProblem.extension =>
            "${l10n.failed}: "
                "${'$error'.replaceAll(RegExp(r'\s+'), ' ').trim()}",
          final problem => [
            problem.text(l10n),
            ?problem.advice(l10n),
          ].join(' · '),
        },
        failed: error != null,
      ));
      return AfterSiteCheck(
        url: checkOf(error),
        again: _again,
        child: error == null
            ? const SizedBox.shrink()
            : RetryWhenOnline(onRetry: _again, child: const SizedBox.shrink()),
      );
    }

    void openSource() => Navigator.push(
      context,
      createRoute(
        page: MangaHomeScreen(
          query: _query,
          source: widget.source,
          isSearch: _query.trim().isNotEmpty,
          found: widget.found,
        ),
      ),
    );
    final tokens = context.shiori;
    final count = hasResults ? pages!.list.length : null;
    final header = InkWell(
      onTap: openSource,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: tokens.density.minTarget),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            ShioriSpace.s16,
            ShioriSpace.s4,
            ShioriSpace.s16,
            ShioriSpace.s4,
          ),
          child: Row(
            spacing: ShioriSpace.s8,
            children: [
              SourceIcon(
                iconUrl: widget.source.iconUrl,
                size: tokens.scaled(24),
              ),
              Expanded(
                child: Text(
                  '${widget.source.name!} · '
                  '${languageName(context, widget.source.lang!)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.text.card.copyWith(color: tokens.color.fg),
                ),
              ),
              if (count != null)
                Text(
                  pages!.hasNextPage ? '$count+' : '$count',
                  style: tokens.caption,
                ),
              const ShioriRowArrow(),
            ],
          ),
        ),
      ),
    );

    final room = GlobalSearchResultCard.roomFor(
      context,
      _cover,
      _around,
      lines: 1,
    );
    return ClipRect(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SizedBox(
            height: room.height,
            child: _isLoading
                ? ListView(
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsetsDirectional.only(
                      start: ShioriSpace.s16,
                    ),
                    children: [
                      for (var i = 0; i < 6; i++)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            top: 2,
                            end: ShioriSpace.s12,
                          ),
                          child: CoverCardSkeleton(
                            width: _cover.width,
                            coverHeight: _cover.height,
                          ),
                        ),
                    ],
                  )
                : ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemExtent: room.width,
                    padding: isTv
                        ? const EdgeInsets.symmetric(horizontal: ShioriSpace.s8)
                        : const EdgeInsetsDirectional.only(
                            start: ShioriSpace.s8,
                            end: ShioriSpace.s12,
                          ),
                    itemCount: pages!.list.length,
                    itemBuilder: (context, index) =>
                        _result(context, pages!.list[index]),
                  ),
          ),
        ],
      ),
    );
  }
}

const _cover = Size(104, 156);

EdgeInsetsGeometry get _around => isTv
    ? const EdgeInsets.all(ShioriSpace.s8)
    : const EdgeInsetsDirectional.only(start: ShioriSpace.s8 - 2);
