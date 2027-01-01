import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/title/widgets/title_state_line.dart';
import 'package:mangayomi/modules/title/widgets/source_trouble.dart';
import 'package:mangayomi/modules/title/widgets/detail_header_action.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/widgets/category_selection_dialog.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/modules/title/manga_detail_view.dart';
import 'package:mangayomi/modules/title/add_to_library.dart';
import 'package:mangayomi/modules/upcoming/release_days_sheet.dart';
import 'package:mangayomi/modules/widgets/next_release_line.dart';
import 'package:mangayomi/modules/widgets/cover_theme.dart';
import 'package:mangayomi/modules/library/widgets/library_dialogs.dart';
import 'package:mangayomi/services/update_errors_provider.dart';

class MangaDetailsView extends ConsumerStatefulWidget {
  final Manga manga;
  final bool sourceExist;
  final Function(bool) checkForUpdate;

  final Widget? instead;
  const MangaDetailsView({
    super.key,
    required this.sourceExist,
    required this.manga,
    required this.checkForUpdate,
    this.instead,
  });

  @override
  ConsumerState<MangaDetailsView> createState() => _MangaDetailsViewState();
}

class _MangaDetailsViewState extends ConsumerState<MangaDetailsView> {
  @override
  Widget build(BuildContext context) {
    final manga = widget.manga;
    final trouble = widget.sourceExist && manga.chapters.isNotEmpty
        ? ref.watch(titleTroubleProvider(manga.id!))
        : null;
    return CoverTheme(
      manga: manga,
      child: Builder(builder: (context) => _page(context, trouble)),
    );
  }

  Widget _page(BuildContext context, UpdateError? trouble) {
    final l10n = l10nLocalizations(context)!;
    final manga = widget.manga;
    final more = trouble == null
        ? null
        : () => showSourceTrouble(
            context,
            ref,
            manga,
            trouble,
            onRetry: () => widget.checkForUpdate(true),
          );
    return Scaffold(
      body: MangaDetailView(
        words: (
          state: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: more,
            child: TitleStateLine(
              manga: manga,
              isLocalArchive: manga.isLocalArchive ?? false,
              sourceExist: widget.sourceExist,
            ),
          ),
          trouble: more == null
              ? null
              : SourceTroubleLine(manga: manga, trouble: trouble!, onTap: more),
          release: NextReleaseLine(
            manga: manga,
            icon: false,
            otherwise: (outlook) => manga.getsNothingMore
                ? l10n.release_none
                : outlook.over
                ? null
                : howOftenItComes(context, outlook),
            onTap: () => showReleaseDays(context, manga),
          ),
        ),
        action: widget.manga.favorite!
            ? DetailHeaderAction(
                icon: Symbols.favorite_rounded,
                label: l10n.in_library,
                active: true,
                onPressed: () async {
                  final gone =
                      await removeTitle(context, widget.manga) &&
                      widget.manga.isImported;
                  if (gone && context.mounted && context.canPop()) {
                    context.pop();
                  }
                },
                onLongPress: () => showCategorySelectionDialog(
                  context: context,
                  ref: ref,
                  itemType: widget.manga.itemType,
                  singleManga: widget.manga,
                ),
              )
            : DetailHeaderAction(
                icon: Symbols.favorite_rounded,
                label: l10n.add_to_library,
                onPressed: () => addToLibraryFlow(context, ref, widget.manga),
              ),
        instead: widget.instead,
        manga: widget.manga,
        sourceExist: widget.sourceExist,
        checkForUpdate: widget.checkForUpdate,
        itemType: widget.manga.itemType,
      ),
    );
  }
}
