import 'package:mangayomi/modules/widgets/nav_item.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ReaderTopBar extends StatelessWidget {
  const ReaderTopBar({
    super.key,
    required this.opacity,
    required this.title,
    required this.chapterTitle,
    required this.onBack,
    required this.onTitle,
    required this.isBookmarked,
    required this.onBookmark,
    required this.menu,
  });

  final double opacity;
  final String title;
  final String chapterTitle;
  final VoidCallback onBack;
  final VoidCallback onTitle;
  final bool isBookmarked;
  final VoidCallback onBookmark;
  final List<ShioriMenuItem?> menu;

  static const height = 48.0;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final l10n = context.l10n;
    Widget glass(Widget child) => ShioriGlass(
      radius: height / 2,
      opacity: opacity,
      child: Material(type: MaterialType.transparency, child: child),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: tabNameMaxScale,
      child: Row(
        spacing: ShioriSpace.s8,
        children: [
          glass(
            SizedBox.square(
              dimension: height,
              child: BackButton(onPressed: onBack),
            ),
          ),
          Expanded(
            child: glass(
              Semantics(
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(height / 2),
                  onTap: onTitle,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: height),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: ShioriSpace.s12,
                        vertical: ShioriSpace.s4,
                      ),
                      child: MergeSemantics(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              title,
                              maxLines:
                                  MediaQuery.textScalerOf(context).scale(1) > 1
                                  ? 2
                                  : 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: tokens.text.row.copyWith(
                                color: c.fg,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              chapterTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: tokens.text.meta.copyWith(color: c.fg),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          glass(
            SizedBox(
              height: height,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: onBookmark,
                    tooltip: isBookmarked
                        ? l10n.remove_bookmark
                        : l10n.bookmark,
                    icon: Icon(
                      Symbols.bookmark_rounded,
                      fill: isBookmarked ? 1 : 0,
                      color: isBookmarked ? c.accentInk : null,
                    ),
                  ),
                  ShioriMenuButton(
                    tooltip: MaterialLocalizations.of(context)
                        .moreButtonTooltip,
                    items: menu,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
