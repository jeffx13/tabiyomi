import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/tracker_library/shelf_cover.dart';
import 'package:mangayomi/modules/tracker_library/shelf_page.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelf.dart';
import 'package:mangayomi/modules/widgets/cover_grid_skeleton.dart';
import 'package:mangayomi/modules/widgets/cover_view_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/library_titles_provider.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class TrackerShelves extends ConsumerStatefulWidget {
  const TrackerShelves({
    super.key,
    this.head,
    required this.shelves,
    this.renew,
  });

  final Widget? head;
  final List<TrackerShelf> shelves;

  final Future<void> Function()? renew;

  @override
  ConsumerState<TrackerShelves> createState() => TrackerShelvesState();
}

class TrackerShelvesState extends ConsumerState<TrackerShelves> {
  final _contents = <String, ShelfContents>{};

  late final AppLifecycleListener _back;
  bool _inSight = false;

  @override
  void initState() {
    super.initState();
    _back = AppLifecycleListener(onResume: _look);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inSight = TickerMode.valuesOf(context).enabled;
    if (inSight && !_inSight) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _look());
    }
    _inSight = inSight;
  }

  @override
  void didUpdateWidget(TrackerShelves oldWidget) {
    super.didUpdateWidget(oldWidget);
    final keys = {for (final shelf in widget.shelves) shelf.key};
    for (final gone in [..._contents.keys.whereNot(keys.contains)]) {
      _contents.remove(gone)!.dispose();
    }
  }

  @override
  void dispose() {
    _back.dispose();
    for (final contents in _contents.values) {
      contents.dispose();
    }
    super.dispose();
  }

  void _look() {
    if (!mounted || !_inSight) return;
    for (final contents in _contents.values) {
      contents.look();
    }
  }

  Future<void> refresh() async {
    ServiceAvailability.forget();
    await widget.renew?.call();
    if (!mounted) return;
    await trackerLibraryCacheRepository.expire([
      for (final shelf in widget.shelves) shelf.key,
    ]);
    final shown = [..._contents.values];
    await Future.wait([for (final contents in shown) contents.ask()]);
    if (mounted) tellOldShown(shown);
  }

  void _retry(int syncId) {
    ServiceAvailability.forget();
    for (final contents in _contents.values) {
      if (contents.failed && contents.shelf.syncId == syncId) contents.ask();
    }
  }

  ShelfContents _contentsOf(TrackerShelf shelf) => _contents.putIfAbsent(
    shelf.key,
    () => ShelfContents(shelf)
      ..addListener(() => setState(() {}))
      ..look(),
  )..shelf = shelf;

  @override
  Widget build(BuildContext context) {
    ref.listen(libraryTitlesProvider, (_, _) {
      for (final contents in _contents.values) {
        if (contents.shelf.onDevice) contents.ask();
      }
    });
    final shelves = widget.shelves;
    final head = widget.head;
    if (shelves.every((shelf) => _contents[shelf.key]?.isEmpty ?? false)) {
      return RefreshIndicator(
        onRefresh: refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (head != null) SliverToBoxAdapter(child: head),
            SliverFillRemaining(
              hasScrollBody: false,
              child: ShioriEmptyState(
                mood: ShioriMood.asleep,
                title: context.l10n.tracker_lists_empty,
              ),
            ),
          ],
        ),
      );
    }
    final before = head == null ? 0 : 1;
    return RefreshIndicator(
      onRefresh: refresh,
      child: LayoutBuilder(
        builder: (context, box) => ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: pageBottomInsets(context),
          itemCount: before + shelves.length,
          itemBuilder: (context, at) {
            if (at < before) return head;
            final index = at - before;
            final contents = _contentsOf(shelves[index]);
            return _Row(
              contents: contents,
              width: _coverWidth(context, box.maxWidth),
              told: shelves
                  .take(index)
                  .any(
                    (above) =>
                        above.syncId == contents.shelf.syncId &&
                        (_contents[above.key]?.failed ?? false),
                  ),
              onRetry: () => _retry(contents.shelf.syncId),
            );
          },
        ),
      ),
    );
  }

  double _coverWidth(BuildContext context, double page) {
    final wanted = context.shiori.scaled(104);
    final room = page - ShioriSpace.s16 + _Row.gap;
    final shown = room / (wanted + _Row.gap);
    final whole = shown.floor();
    return whole > 0 && shown - whole < 0.15
        ? room / (whole + 0.25) - _Row.gap
        : wanted;
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.contents,
    required this.width,
    required this.told,
    required this.onRetry,
  });

  static const gap = ShioriSpace.s12;

  final ShelfContents contents;

  final double width;

  final bool told;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (contents.failed && told ||
        contents.isEmpty && contents.shelf.status != null) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_heading(context), _below(context)],
    );
  }

  Widget _heading(BuildContext context) {
    final tokens = context.shiori;
    final open = contents.entries.isEmpty
        ? null
        : () => Navigator.of(
            context,
            rootNavigator: true,
          ).push(createRoute<void>(page: ShelfPage(contents: contents)));
    return Semantics(
      header: true,
      button: open != null,
      child: InkWell(
        onTap: open,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.density.minTarget),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              ShioriSpace.s16,
              ShioriSpace.s8,
              ShioriSpace.s12,
              ShioriSpace.s4,
            ),
            child: Row(
              children: [
                Expanded(
                  child: ShelfName(
                    contents,
                    style: tokens.text.row.copyWith(
                      color: tokens.color.fg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (open != null) const ShioriRowArrow(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _below(BuildContext context) {
    final l10n = context.l10n;
    if (contents.failed) return _failure(context);
    if (contents.isEmpty) {
      return ShioriEmptyState(
        mood: ShioriMood.searching,
        title: l10n.no_result,
        compact: true,
      );
    }
    return SizedBox(
      height:
          width / coverAspect +
          CoverTile.wordsHeight(context) +
          2 * ShioriSpace.s4,
      child: contents.came != null
          ? _covers(
              contents.entries.length,
              (i) => ShelfCover(
                contents: contents,
                entry: contents.entries[i],
                width: width,
              ),
            )
          : ShioriLoadingRegion(
              label: l10n.loading,
              child: _covers(
                12,
                (_) => CoverCardSkeleton(
                  width: width,
                  coverHeight: width / coverAspect,
                ),
                physics: const NeverScrollableScrollPhysics(),
              ),
            ),
    );
  }

  Widget _covers(
    int count,
    Widget Function(int index) cover, {
    ScrollPhysics? physics,
  }) => ListView.builder(
    key: PageStorageKey(contents.shelf.key),
    scrollDirection: Axis.horizontal,
    physics: physics,
    padding: const EdgeInsetsDirectional.fromSTEB(
      ShioriSpace.s16,
      ShioriSpace.s4,
      ShioriSpace.s16 - gap,
      ShioriSpace.s4,
    ),
    itemCount: count,
    itemExtent: width + gap,
    itemBuilder: (_, i) =>
        Align(alignment: AlignmentDirectional.topStart, child: cover(i)),
  );

  Widget _failure(BuildContext context) => Semantics(
    container: true,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(
        start: ShioriSpace.s16,
        end: ShioriSpace.s8,
      ),
      child: Row(
        spacing: ShioriSpace.s8,
        children: [
          Expanded(
            child: Text(
              contents.failure,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: context.shiori.caption,
            ),
          ),
          ShioriButton.quiet(label: context.l10n.retry, onPressed: onRetry),
        ],
      ),
    ),
  );
}
