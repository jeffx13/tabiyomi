import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class PickTitles extends ConsumerStatefulWidget {
  const PickTitles({super.key, required this.titles});

  final List<Manga> titles;

  @override
  ConsumerState<PickTitles> createState() => _PickTitlesState();
}

class _PickTitlesState extends ConsumerState<PickTitles> {
  final _picked = <int>{};
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final shown = [
      for (final manga in widget.titles)
        if ((manga.name ?? '').toLowerCase().contains(_query)) manga,
    ];
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ShioriSpace.s16,
              vertical: ShioriSpace.s8,
            ),
            child: ShioriSearchField(
              hint: MaterialLocalizations.of(context).searchFieldLabel,
              onChanged: (words) =>
                  setState(() => _query = words.trim().toLowerCase()),
            ),
          ),
          Flexible(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) {
                final manga = shown[i];
                final id = manga.id!;
                final picked = _picked.contains(id);
                return Semantics(
                  selected: picked,
                  child: ShioriListRow(
                    leading: ShioriThumbnail(
                      child: RetriedCover(
                        resolveCoverImage(manga, ref, line: true),
                      ),
                    ),
                    title: manga.name ?? '',
                    titleMaxLines: 2,
                    selected: picked,
                    trailing: Icon(
                      picked
                          ? Symbols.check_circle_rounded
                          : Symbols.circle_rounded,
                      fill: picked ? 1 : 0,
                      size: tokens.scaled(24),
                      color: picked ? tokens.color.accentInk : null,
                    ),
                    onTap: () => setState(
                      () => picked ? _picked.remove(id) : _picked.add(id),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(ShioriSpace.s16),
            child: ShioriButton(
              label: _picked.isEmpty
                  ? l10n.add
                  : l10n.add_n_titles(_picked.length),
              onPressed: _picked.isEmpty
                  ? null
                  : () => Navigator.pop(context, _picked),
            ),
          ),
        ],
      ),
    );
  }
}
