import 'package:mangayomi/modules/library/widgets/library_grid_layout.dart';
import 'package:mangayomi/modules/tracker_library/shelf_cover.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelf.dart';
import 'package:mangayomi/modules/widgets/cover_view_widget.dart';
import 'package:mangayomi/modules/widgets/refresh_action.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ShelfPage extends StatelessWidget {
  const ShelfPage({super.key, required this.contents});

  final ShelfContents contents;

  Future<void> _refresh() async {
    ServiceAvailability.forget();
    await contents.ask();
    tellOldShown([contents]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: ListenableBuilder(
        listenable: contents,
        builder: (_, _) => ShelfName(contents),
      ),
      actions: [RefreshAction(onRefresh: _refresh)],
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: ListenableBuilder(
        listenable: contents,
        builder: (context, _) => GridView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: pageInsets(context) + const EdgeInsets.all(ShioriSpace.s16),
          gridDelegate: LibraryGridDelegate(
            below: CoverTile.wordsHeight(context),
          ),
          itemCount: contents.entries.length,
          itemBuilder: (_, i) => LayoutBuilder(
            builder: (_, box) => Align(
              alignment: Alignment.topCenter,
              child: ShelfCover(
                contents: contents,
                entry: contents.entries[i],
                width: box.maxWidth,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class ShelfName extends StatelessWidget {
  const ShelfName(this.contents, {super.key, this.style});

  final ShelfContents contents;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: contents.shelf.title,
      children: [
        if (contents.shelf.status != null && contents.entries.isNotEmpty)
          TextSpan(
            text: '  ${contents.entries.length}',
            style: context.shiori.caption,
          ),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: style,
  );
}
