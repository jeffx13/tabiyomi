import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:mangayomi/modules/widgets/next_release_line.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:shiori/shiori.dart';

import 'package:mangayomi/modules/title/tv/widgets/tv_key_utils.dart';
import 'package:mangayomi/modules/title/widgets/words_beside_cover.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/status_names.dart';

const _coverWidth = 150.0;
const _coverHeight = _coverWidth / 0.68;

class TvDetailLeftInfo extends StatelessWidget {
  const TvDetailLeftInfo({
    super.key,
    required this.manga,
    required this.cover,
    required this.length,
    required this.watched,
    required this.resume,
    required this.locked,
    required this.actionFocus,
    required this.trouble,
    required this.install,
    required this.onPlay,
    required this.onToggleLibrary,
    required this.onCategories,
    required this.onTracking,
    required this.onBrowser,
    required this.onRelated,
    required this.onMigrate,
    required this.onMarkAll,
    required this.onExitUp,
  });

  final Manga manga;
  final ImageProvider cover;

  final String length;
  final int watched;
  final Chapter? resume;

  final Chapter? locked;
  final List<FocusNode> actionFocus;

  final Widget? trouble;

  final ({String label, VoidCallback onPressed})? install;
  final VoidCallback onPlay;
  final VoidCallback onToggleLibrary;
  final VoidCallback onCategories;
  final VoidCallback onTracking;
  final VoidCallback onBrowser;
  final VoidCallback onRelated;
  final VoidCallback onMigrate;

  final VoidCallback? onMarkAll;
  final VoidCallback onExitUp;

  @override
  Widget build(BuildContext context) {
    final accent = context.shiori.color.accentInk;
    final l10n = context.l10n;
    final local = manga.isLocalArchive ?? false;
    final genres = (manga.genre ?? const <String>[])
        .where((g) => g.trim().isNotEmpty)
        .toList();
    final metaBits = <String>[
      if (manga.status != Status.unknown)
        getMangaStatusName(manga.status, context),
      length,
      if (!local) manga.source ?? '',
      if ((manga.author ?? '').isNotEmpty) manga.author!,
    ].where((s) => s.isNotEmpty).join('   ·   ');
    final favorite = manga.favorite ?? false;
    final resumeWord = resume == null
        ? l10n.play
        : (resume!.isRead ?? false)
        ? l10n.watch_again
        : (watched > 0 ? l10n.continue_reading : l10n.play);
    final resumeName = resume == null
        ? ''
        : nameOfChapter(resume!, manga, l10n).trim();
    final resumeLabel = switch (locked) {
      final next? =>
        '${nameOfChapter(next, manga, l10n).trim()}  ·  '
            '${lockInWords(l10n, next.locked!)}',
      null when resumeName.isEmpty => resumeWord,
      null => '$resumeWord  ·  $resumeName',
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 20, 32, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(ShioriShape.card),
                child: SizedBox(
                  width: _coverWidth,
                  height: _coverHeight,
                  child: Image(image: cover, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(width: 22),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _coverHeight),
                  child: WordsBesideCover(
                    names: Padding(
                      padding: EdgeInsets.only(
                        bottom: metaBits.isEmpty ? 0 : 10,
                      ),
                      child: Text(
                        manga.name ?? '',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: ShioriType.reference.screenTitle.fontSize,
                          fontWeight: FontWeight.w800,
                          height: 1.12,
                        ),
                      ),
                    ),
                    state: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: metaBits.isEmpty
                          ? null
                          : Text(
                              metaBits,
                              style: TextStyle(
                                fontSize: ShioriType.reference.row.fontSize,
                                color: context.shiori.color.fgMuted,
                              ),
                            ),
                    ),
                    trouble: trouble,
                    release: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NextReleaseLine(manga: manga),
                        if (genres.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final g in genres.take(8))
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(
                                      alpha: Alphas.focus,
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      ShioriShape.sheet,
                                    ),
                                  ),
                                  child: Text(
                                    g,
                                    style: TextStyle(
                                      fontSize:
                                          ShioriType.reference.meta.fontSize,
                                      color: context.shiori.color.fg,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if ((manga.description ?? '').isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              manga.description!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: ShioriType.reference.row.fontSize,
                height: 1.45,
                color: context.shiori.color.fg.withValues(alpha: 0.82),
              ),
            ),
          ],
          const SizedBox(height: 16),
          TvDetailActionButton(
            focusNode: actionFocus[0],
            autofocus: true,
            accent: accent,
            primary: true,
            icon: install != null
                ? Symbols.download_rounded
                : locked != null
                ? Symbols.lock_rounded
                : Symbols.play_arrow_rounded,
            label: install?.label ?? resumeLabel,
            onPressed: install?.onPressed ?? (locked == null ? onPlay : null),
            onExitUp: onExitUp,
          ),
          const SizedBox(height: 4),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    TvDetailActionButton(
                      focusNode: actionFocus[1],
                      accent: accent,
                      icon: Symbols.favorite_rounded,
                      filled: favorite,
                      label: favorite
                          ? context.l10n.in_library
                          : context.l10n.add_to_library,
                      onPressed: onToggleLibrary,
                    ),
                    TvDetailActionButton(
                      focusNode: actionFocus[2],
                      accent: accent,
                      icon: Symbols.label_rounded,
                      label: context.l10n.categories,
                      onPressed: onCategories,
                    ),
                    TvDetailActionButton(
                      focusNode: actionFocus[5],
                      accent: accent,
                      icon: Symbols.sync_alt_rounded,
                      label: context.l10n.tracking,
                      onPressed: onTracking,
                    ),
                    if (!local)
                      TvDetailActionButton(
                        focusNode: actionFocus[3],
                        accent: accent,
                        icon: Symbols.public_rounded,
                        label: context.l10n.webview,
                        onPressed: onBrowser,
                      ),
                    TvDetailActionButton(
                      focusNode: actionFocus[4],
                      accent: accent,
                      icon: Symbols.account_tree_rounded,
                      label: context.l10n.related_titles,
                      onPressed: onRelated,
                    ),
                    TvDetailActionButton(
                      focusNode: actionFocus[6],
                      accent: accent,
                      icon: Symbols.swap_horiz_rounded,
                      label: context.l10n.migrate,
                      onPressed: onMigrate,
                    ),
                    if (onMarkAll case final markAll?)
                      TvDetailActionButton(
                        focusNode: actionFocus[7],
                        accent: accent,
                        icon: Symbols.done_all_rounded,
                        label: manga.itemType.markAll(
                          context.l10n,
                          heard: isAudioTitle(manga),
                        ),
                        onPressed: markAll,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TvDetailActionButton extends StatefulWidget {
  const TvDetailActionButton({
    super.key,
    required this.accent,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.focusNode,
    this.autofocus = false,
    this.primary = false,
    this.filled = false,
    this.onExitUp,
  });

  final Color accent;
  final IconData icon;
  final String label;

  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool primary;

  final bool filled;
  final VoidCallback? onExitUp;

  @override
  State<TvDetailActionButton> createState() => _TvDetailActionButtonState();
}

class _TvDetailActionButtonState extends State<TvDetailActionButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final bg = _focused
        ? accent
        : widget.primary
        ? accent.withValues(alpha: Alphas.accentTint)
        : Colors.white.withValues(alpha: 0.05);
    final fg = _focused ? ShioriColors.onFill(accent) : context.shiori.color.fg;
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && isTvSelectKey(event.logicalKey)) {
          widget.onPressed?.call();
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            // A fixed target may be scrolled off and drop focus
            node.focusInDirection(TraversalDirection.right);
            return KeyEventResult.handled;
          }
          if (widget.onExitUp != null &&
              event.logicalKey == LogicalKeyboardKey.arrowUp) {
            widget.onExitUp!();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: ShioriMotion.fast,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(ShioriShape.card),
          ),
          child: LockedFaint(
            locked: widget.onPressed == null,
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  fill: widget.filled ? 1 : 0,
                  color: _focused ? ShioriColors.onFill(accent) : accent,
                  size: 22,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                      fontSize: ShioriType.reference.body.fontSize,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
