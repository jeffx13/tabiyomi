import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/book_reader/book_finds.dart';
import 'package:mangayomi/modules/book_reader/book_numbers.dart';
import 'package:mangayomi/modules/book_reader/book_way_back.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';

class BookSearchTab extends StatefulWidget {
  const BookSearchTab({
    super.key,
    required this.book,
    required this.finds,
    required this.moves,
    required this.at,
    required this.autofocus,
  });
  final OpenBook book;
  final BookFinds finds;
  final BookWayBack moves;

  final Map<String, dynamic>? at;
  final bool autofocus;

  @override
  State<BookSearchTab> createState() => _SearchState();
}

class _SearchState extends State<BookSearchTab> {
  late final _field = TextEditingController(
    text: widget.finds.searchResults.value.query,
  );
  final _scroll = ScrollController();
  final _list = ListController();

  Object? _placed;

  late final _numbers = BookNumbers.of(
    widget.book,
    section: widget.at?['index'] as int? ?? 0,
  );

  int? _rowAsked(String typed) {
    if (_numbers case final numbers?) {
      final number = double.tryParse(typed.replaceAll(',', '.'));
      return number == null ? null : numbers.rowOf(number);
    }
    final n = int.tryParse(typed);
    return n != null && n >= 1 && n <= widget.book.rows.length ? n - 1 : null;
  }

  @override
  void dispose() {
    _field.dispose();
    _scroll.dispose();
    _list.dispose();
    super.dispose();
  }

  void _place(BookSearch search, int index) {
    _placed = search.sections;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_list.isAttached) return;
      _list.jumpToItem(index: index, scrollController: _scroll, alignment: 0.3);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final finds = widget.finds;
    final scheme = Theme.of(context).colorScheme;
    final book = widget.book;
    final typed = _field.text.trim();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: ShioriSearchField(
            controller: _field,
            autofocus: widget.autofocus,
            hint: l10n.book_search_hint,
            onChanged: (q) {
              if (q.isEmpty) finds.clearSearch();
              setState(() {});
            },
            onSubmitted: (q) {
              if (q.trim().isNotEmpty) finds.search(q.trim());
            },
          ),
        ),
        if (book.web)
          if (_rowAsked(typed) case final row?)
            ListTile(
              leading: const Icon(Symbols.find_in_page_rounded),
              title: Text(l10n.book_go_to_chapter(typed)),
              subtitle: book.rowName(row).isEmpty
                  ? null
                  : Text(
                      book.rowName(row),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: () {
                Navigator.pop(context);
                unawaited(widget.moves.jump('goTo', ['$row']));
              },
            ),
        if (!book.web &&
            (RegExp(r'^\s*\d+\s*$').hasMatch(_field.text) ||
                book.info?.lastPage != null &&
                    RegExp(
                      r'^\s*(?=[mdclxvi])m*(cm|cd|d?c{0,3})(xc|xl|l?x{0,3})(ix|iv|v?i{0,3})\s*$',
                      caseSensitive: false,
                    ).hasMatch(_field.text)))
          ListTile(
            leading: const Icon(Symbols.find_in_page_rounded),
            title: Text(l10n.book_go_to_page(typed)),
            onTap: () {
              Navigator.pop(context);
              unawaited(widget.moves.jump('goToPage', [typed]));
            },
          ),
        Expanded(
          child: ValueListenableBuilder<BookSearch>(
            valueListenable: finds.searchResults,
            builder: (context, search, _) {
              if (search.query.isEmpty) return const SizedBox.shrink();
              final entries = search.entries;
              final head = <Widget>[
                if (!search.done)
                  LinearProgressIndicator(value: search.progress),
                if (search.done && search.missing.isNotEmpty)
                  _NotDownloaded(book: book, finds: finds, search: search),
                if (search.done && !search.all)
                  ListTile(
                    leading: const Icon(Symbols.manage_search_rounded),
                    title: Text(l10n.book_search_all_chapters),
                    subtitle: Text(l10n.book_search_opened_only),
                    onTap: () => finds.search(
                      search.query,
                      all: true,
                      upTo: search.upTo,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Text(
                    l10n.book_search_count(search.count),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              ];
              final at = widget.moves.pageCfi;
              int? here;
              var before = -1;
              var shown = -1;
              for (final (i, entry) in entries.indexed) {
                if (entry case (final BookSearchHit hit, final int number)) {
                  if (number == finds.hitShown) shown = i;
                  if (at != null && compareCfi(hit.cfi, at) < 0) {
                    before = i;
                  } else {
                    here ??= i > 0 && entries[i - 1] is String ? i - 1 : i;
                  }
                }
              }
              if (before < 0) {
                here = null;
              } else {
                here ??= entries.length;
              }
              final target = shown < 0 ? before : shown;
              if (search.done &&
                  target >= 0 &&
                  !identical(_placed, search.sections)) {
                _place(search, head.length + target);
              }
              final divider = Divider(
                height: ShioriSpace.s8,
                thickness: 1,
                color: context.shiori.color.accentInk,
              );
              Widget row(int i) {
                if (i < head.length) return head[i];
                final entry = entries[i - head.length];
                if (entry is String) {
                  return ShioriSectionHeader(title: entry, overline: true);
                }
                final (hit, number) = entry as (BookSearchHit, int);
                return ListTile(
                  dense: true,
                  selected: number == finds.hitShown,
                  title: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: hit.pre),
                        TextSpan(
                          text: hit.match,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        TextSpan(text: hit.post),
                      ],
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    finds.showHit(number);
                  },
                );
              }

              final list = NotificationListener<UserScrollNotification>(
                onNotification: (_) {
                  _placed = search.sections;
                  return false;
                },
                child: SuperListView.builder(
                  controller: _scroll,
                  listController: _list,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: head.length + entries.length,
                  itemBuilder: (context, i) {
                    final entry = i - head.length;
                    final last = i == head.length + entries.length - 1;
                    return entry == here || last && here == entries.length
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: entry == here
                                ? [divider, row(i)]
                                : [row(i), divider],
                          )
                        : row(i);
                  },
                ),
              );
              if (search.failed.isEmpty) return list;
              return Column(
                children: [
                  ChaptersNotLoaded(
                    book,
                    search.failed,
                    onRetry: () => finds.search(
                      search.query,
                      all: search.all,
                      upTo: search.upTo,
                    ),
                  ),
                  Expanded(child: list),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _NotDownloaded extends ConsumerWidget {
  const _NotDownloaded({
    required this.book,
    required this.finds,
    required this.search,
  });
  final OpenBook book;
  final BookFinds finds;
  final BookSearch search;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    ref.watch(downloadedChapterIdsProvider);
    final web = finds.downloaded?.call();
    final left = [
      for (final i in search.missing)
        if (web == null || !web.here.contains(i)) i,
    ];
    final arrived = left.length < search.missing.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (arrived)
          ListTile(
            leading: const Icon(Symbols.refresh_rounded),
            title: Text(l10n.book_search_again),
            onTap: () => finds.search(search.query, upTo: search.upTo),
          ),
        if (left.isNotEmpty)
          ListTile(
            leading: const Icon(Symbols.cloud_off_rounded),
            title: Text(l10n.book_search_not_downloaded(left.length)),
            subtitle: Text(
              chaptersNamed(book, left),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: l10n.download,
              icon: const Icon(Symbols.download_rounded),
              onPressed: () => finds.download(left),
            ),
          ),
      ],
    );
  }
}

class ChaptersNotLoaded extends StatelessWidget {
  const ChaptersNotLoaded(
    this.book,
    this.chapters, {
    super.key,
    required this.onRetry,
  });
  final OpenBook book;
  final List<int> chapters;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Symbols.cloud_off_rounded),
    title: Text(context.l10n.book_chapters_not_loaded(chapters.length)),
    subtitle: Text(
      chaptersNamed(book, chapters),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: IconButton(
      tooltip: context.l10n.retry,
      icon: const Icon(Symbols.refresh_rounded),
      onPressed: onRetry,
    ),
  );
}
