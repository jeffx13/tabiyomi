import 'package:mangayomi/modules/widgets/cover_hero.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/in_library_badge.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/widgets/bottom_text_widget.dart';
import 'package:mangayomi/modules/widgets/text_lines_height.dart';
import 'package:mangayomi/utils/tv_keys.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/headers.dart';

class GlobalSearchResultCard extends ConsumerStatefulWidget {
  final MManga manga;
  final Source source;

  final double width, height;
  final EdgeInsetsGeometry padding;

  final bool anySource;
  final bool autofocus;

  final int lines;
  final VoidCallback onActivate;
  final VoidCallback? onLongPress;

  const GlobalSearchResultCard({
    super.key,
    required this.manga,
    required this.source,
    required this.width,
    required this.height,
    required this.padding,
    required this.onActivate,
    this.onLongPress,
    this.anySource = false,
    this.autofocus = false,
    this.lines = 2,
  });

  static const _ring = 2.0;

  static Size roomFor(
    BuildContext context,
    Size cover,
    EdgeInsetsGeometry around, {
    int lines = 2,
  }) {
    final text = context.shiori.text;
    return around.inflateSize(
      Size(
        cover.width + 2 * _ring,
        cover.height +
            2 * _ring +
            ShioriSpace.s4 +
            textLinesHeight(
              context,
              text.card.copyWith(fontSize: text.meta.fontSize),
              lines,
            ),
      ),
    );
  }

  @override
  ConsumerState<GlobalSearchResultCard> createState() =>
      _GlobalSearchResultCardState();
}

final _libraryShows = StreamProvider.autoDispose
    .family<Map<Object, List<Manga>>, ItemType>(
      (ref, itemType) => mangaRepository
          .watchFavorites(itemType)
          .map((all) => groupBy(all, (m) => showIdentity(m.name))),
    );

class _GlobalSearchResultCardState extends ConsumerState<GlobalSearchResultCard>
    with AutomaticKeepAliveClientMixin<GlobalSearchResultCard> {
  bool _focused = false;

  late Stream<List<Manga>>? _ownTitle = _watch();

  Stream<List<Manga>>? _watch() => widget.anySource
      ? null
      : mangaRepository.watchByLangNameSource(
          widget.source.lang,
          widget.manga.name?.trim(),
          widget.source.name,
        );

  @override
  void didUpdateWidget(GlobalSearchResultCard old) {
    super.didUpdateWidget(old);
    if (old.source.lang != widget.source.lang ||
        old.source.name != widget.source.name ||
        old.source.itemType != widget.source.itemType ||
        old.manga.name != widget.manga.name ||
        old.anySource != widget.anySource) {
      _ownTitle = _watch();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tokens = context.shiori;
    final anywhere = widget.anySource
        ? (ref.watch(_libraryShows(widget.source.itemType)).value ??
              const {})[showIdentity(widget.manga.name?.trim())]
        : null;
    // Without Focus a remote can't reach the covers
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f && context.mounted && Scrollable.maybeOf(context) != null) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: ShioriMotion.standard,
            curve: Curves.easeOut,
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && tvIsSelectKey(event.logicalKey)) {
          widget.onActivate();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Padding(
        padding: widget.padding,
        child: AnimatedContainer(
          duration: ShioriMotion.fast,
          curve: Curves.easeOut,
          transform: Matrix4.identity()
            ..scaleByDouble(
              _focused ? 1.06 : 1.0,
              _focused ? 1.06 : 1.0,
              _focused ? 1.06 : 1.0,
              1,
            ),
          transformAlignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ShioriShape.cover),
            border: Border.all(
              color: _focused ? tokens.color.accentInk : Colors.transparent,
              width: GlobalSearchResultCard._ring,
            ),
          ),
          child: CoverFlight(
            of: widget.manga.link ?? widget.manga.name,
            image: coverProvider(
              toImgUrl(widget.manga.imageUrl ?? ''),
              headers: ref.watch(
                headersProvider(
                  source: widget.source.name!,
                  lang: widget.source.lang!,
                  sourceId: widget.source.id,
                ),
              ),
            ),
            builder: (context, fly, leaving) => GestureDetector(
              onTap: () {
                leaving();
                widget.onActivate();
              },
              onLongPress: widget.onLongPress,
              onSecondaryTap: widget.onLongPress,
              child: StreamBuilder(
                stream: _ownTitle,
                builder: (context, snapshot) {
                  final found = anywhere ?? snapshot.data ?? const <Manga>[];
                  final matched =
                      found.firstWhereOrNull(
                        (m) =>
                            m.lang == widget.source.lang &&
                            m.source == widget.source.name,
                      ) ??
                      found.firstOrNull;
                  final inLibrary = matched?.favorite ?? false;
                  final sameName =
                      matched?.name?.trim() == widget.manga.name?.trim();
                  return SizedBox(
                    width: widget.width,
                    child: Column(
                      children: [
                        fly(
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              ShioriShape.cover,
                            ),
                            child: SizedBox(
                              width: widget.width,
                              height: widget.height,
                              child: ColoredBox(
                                color: tokens.color.ink2,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    _cover(context, sameName ? matched : null),
                                    if (inLibrary) ...[
                                      const ColoredBox(color: inLibraryVeil),
                                      const PositionedDirectional(
                                        top: ShioriSpace.s8,
                                        start: ShioriSpace.s8,
                                        child: InLibraryBadge(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        BottomTextWidget(
                          fontSize: tokens.text.meta.fontSize,
                          text: widget.manga.name!,
                          isLoading: true,
                          textColor: tokens.color.fg,
                          maxLines: widget.lines,
                          isComfortableGrid: true,
                          tight: true,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cover(BuildContext context, Manga? matched) {
    if (matched?.customCoverImage != null) {
      return Image(image: customCoverThumbnail(matched!), fit: BoxFit.cover);
    }
    return cachedNetworkImage(
      headers: ref.watch(
        headersProvider(
          source: widget.source.name!,
          lang: widget.source.lang!,
          sourceId: widget.source.id,
        ),
      ),
      imageUrl: toImgUrl(
        [
              matched?.coverUrl,
              widget.manga.imageUrl,
            ].nonNulls.where((url) => url.isNotEmpty).firstOrNull ??
            '',
      ),
      width: widget.width,
      height: widget.height,
      fit: BoxFit.cover,
    );
  }

  @override
  bool get wantKeepAlive => true;
}
