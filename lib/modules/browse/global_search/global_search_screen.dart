import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/desktop_keys.dart';
import 'package:mangayomi/modules/widgets/fold_row.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/discovery/source_queries.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/modules/source/manga_home_screen.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/fetch_gate.dart';
import 'package:mangayomi/modules/widgets/search_in_bar.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/installed_sources_provider.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/modules/browse/global_search/no_sources_reason.dart';
import 'package:mangayomi/modules/browse/global_search/source_search_row.dart';

class GlobalSearchScreen extends ConsumerStatefulWidget {
  final String? search;
  final ItemType itemType;

  final TrackSearch? found;

  final TitleNames? names;
  const GlobalSearchScreen({
    this.search,
    required this.itemType,
    this.found,
    this.names,
    super.key,
  });

  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  String _query = "";
  final _textEditingController = TextEditingController();
  final _field = FocusNode();

  var _search = 0;
  var _fetchGate = FetchGate(3);

  late final SourceQueries? _queries = () {
    final found = widget.found;
    final names =
        widget.names ??
        (found?.syncId == TrackerProviders.anilist.syncId
            ? TitleNames(anilistId: found?.mediaId)
            : null);
    final search = widget.search;
    return names == null || search == null
        ? null
        : SourceQueries(search, names, itemType: widget.itemType);
  }();

  final _asked = <int?, String>{};

  var _installedSources = const <Source>[];
  var sourceList = const <Source>[];

  void _readSources() {
    ref.watch(installedSourcesProvider);
    final pinnedOnly = ref.watch(onlyIncludePinnedSourceStateProvider);
    final showNsfw = ref.watch(showNSFWStateProvider);
    _installedSources = sourceRepository.getUsableByItemType(widget.itemType);
    final wanted = {
      for (final source in _installedSources)
        if ((!pinnedOnly || (source.isPinned ?? false)) &&
            (showNsfw || !(source.isNsfw ?? false)))
          source.id: source,
    };
    _withResults.removeWhere((id) => !wanted.containsKey(id));
    _nothingToShow.removeWhere((id, _) => !wanted.containsKey(id));
    sourceList = [
      for (final source in sourceList) ?wanted.remove(source.id),
      ...wanted.values,
    ];
  }

  final Map<int, SourceNothing> _nothingToShow = {};

  final _retry = ValueNotifier(0);

  final Set<int> _withResults = {};

  List<Source> get _rows {
    final byId = {for (final s in sourceList) s.id: s};
    return [
      for (final id in _withResults) byId[id]!,
      for (final source in sourceList)
        if (!_withResults.contains(source.id)) source,
    ];
  }

  @override
  void initState() {
    super.initState();
    _textEditingController.text = widget.search ?? "";
    _query = widget.search ?? "";
  }

  void _run(String query) => setState(() {
    _query = query.trim();
    _search++;
    _fetchGate = FetchGate(3);
    _asked.clear();
    _nothingToShow.clear();
    _withResults.clear();
  });

  void _answered(Source source, SourceNothing? nothing) {
    final id = source.id;
    if (id == null) return;
    if (nothing == null
        ? _withResults.contains(id)
        : _nothingToShow[id] == nothing) {
      return;
    }
    final search = _search;
    // Called during the child's build, so defer setState
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || search != _search) return;
      setState(() {
        if (nothing == null) {
          _withResults.add(id);
        } else {
          _nothingToShow[id] = nothing;
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    _readSources();
    final query = _query;
    final ofEntry = _ofEntry;

    final page = Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        actions: [
          SearchInBar(
            alone: true,
            hint: context.l10n.search_all_kind_sources(
              widget.itemType.localized(context.l10n),
            ),
            onBack: () => Navigator.pop(context),
            onSubmitted: _run,
            onCleared: () {
              if (_query.isNotEmpty) _run('');
            },
            controller: _textEditingController,
            focusNode: _field,
            autofocus: _textEditingController.text.isEmpty,
          ),
        ],
      ),
      body: sourceList.isEmpty
          ? NoSourcesState(
              itemType: widget.itemType,
              installed: _installedSources.length,
              pinnedOnly: ref.watch(onlyIncludePinnedSourceStateProvider),
            )
          // Not lazy, collapsing rows make a lazy list jump
          : SingleChildScrollView(
              padding: pageBottomInsets(context),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                children: [
                  _progress(context),
                  for (final source in _rows)
                    SourceSearchRow(
                      key: ValueKey('$_search#${source.id}'),
                      query: query,
                      source: source,
                      fetchGate: _fetchGate,
                      onAnswer: (nothing) => _answered(source, nothing),
                      retry: _retry,
                      onAskedAgain: () =>
                          setState(() => _nothingToShow.remove(source.id)),
                      found: ofEntry ? widget.found : null,
                      ownQuery: ofEntry ? _ownQuery(source) : null,
                    ),
                  _nothingToShowGroup(context),
                ],
              ),
            ),
    );
    return PageKeys(find: _field.requestFocus, child: page);
  }

  Widget _progress(BuildContext context) {
    final answered = _withResults.length + _nothingToShow.length;
    final all = sourceList.length;
    final tokens = context.shiori;
    return Visibility(
      visible: answered < all,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ShioriSpace.s16,
          ShioriSpace.s4,
          ShioriSpace.s16,
          0,
        ),
        child: Row(
          spacing: ShioriSpace.s12,
          children: [
            Expanded(
              child: ShioriProgressBar(value: answered / all, height: 2),
            ),
            Text(
              context.l10n.sources_answered(answered, all),
              style: tokens.caption,
            ),
          ],
        ),
      ),
    );
  }

  bool get _ofEntry => _query.trim() == widget.search?.trim();

  Future<String> Function()? _ownQuery(Source source) {
    final queries = _queries;
    return queries == null
        ? null
        : () async =>
              _asked[source.id] = await queries.forLanguage(source.lang ?? '');
  }

  bool _nothingOpen = false;

  Widget _nothingToShowGroup(BuildContext context) {
    if (_nothingToShow.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final byId = {for (final s in sourceList) s.id: s};
    final count = _nothingToShow.length;
    final failed = _nothingToShow.values.where((e) => e.failed).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FoldRow(
          title: _query.trim().isEmpty
              ? l10n.sources_not_loaded(count)
              : l10n.sources_with_no_results(count),
          open: _nothingOpen,
          onTap: () => setState(() => _nothingOpen = !_nothingOpen),
        ),
        if (failed > 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ShioriButton.quiet(
              label: l10n.retry_failed_sources(failed),
              icon: Symbols.refresh_rounded,
              onPressed: () => _retry.value++,
            ),
          ),
        if (_nothingOpen)
          for (final entry in _nothingToShow.entries)
            if (byId[entry.key] != null)
              ShioriListRow(
                onTap: () {
                  final q = _asked[entry.key] ?? _query;
                  Navigator.push(
                    context,
                    createRoute(
                      page: MangaHomeScreen(
                        query: q,
                        source: byId[entry.key]!,
                        isSearch: q.trim().isNotEmpty,
                        found: _ofEntry ? widget.found : null,
                      ),
                    ),
                  );
                },
                title: byId[entry.key]!.name!,
                subtitle: entry.value.reason,
                trailing: const ShioriRowArrow(),
              ),
      ],
    );
  }

  @override
  void dispose() {
    _textEditingController.dispose();
    _field.dispose();
    _retry.dispose();
    super.dispose();
  }
}
