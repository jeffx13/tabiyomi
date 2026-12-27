import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void showLocalFolderHelp(BuildContext context) {
  final data = (
    "LocalFolder",
    [
      (
        "MangaName",
        [
          ("cover.jpg", Symbols.image_rounded),
          (
            "Chapter1",
            [
              ("Page1.jpg", Symbols.image_rounded),
              ("Page2.jpeg", Symbols.image_rounded),
              ("Page3.png", Symbols.image_rounded),
              ("Page4.webp", Symbols.image_rounded),
            ],
          ),
          ("Chapter2.cbz", Symbols.folder_zip_rounded),
          ("Chapter3.cbr", Symbols.folder_zip_rounded),
          ("Chapter4.zip", Symbols.folder_zip_rounded),
          ("Chapter5.rar", Symbols.folder_zip_rounded),
          ("Chapter6.cbt", Symbols.folder_zip_rounded),
          ("Chapter7.tar", Symbols.folder_zip_rounded),
        ],
      ),
      (
        "AnimeName",
        [
          ("cover.jpg", Symbols.image_rounded),
          ("Episode1.mp4", Symbols.video_file_rounded),
          (
            "Episode1_subtitles",
            [
              ("en.srt", Symbols.subtitles_rounded),
              ("de.srt", Symbols.subtitles_rounded),
            ],
          ),
          ("Episode2.mov", Symbols.video_file_rounded),
          ("Episode3.avi", Symbols.video_file_rounded),
          ("Episode4.flv", Symbols.video_file_rounded),
          ("Episode5.wmv", Symbols.video_file_rounded),
          ("Episode6.mpeg", Symbols.video_file_rounded),
          ("Episode7.mkv", Symbols.video_file_rounded),
          ("Episode8.webm", Symbols.video_file_rounded),
        ],
      ),
      (
        "AudiobookName",
        [
          ("cover.jpg", Symbols.image_rounded),
          ("Part1.m4b", Symbols.headphones_rounded),
          ("Part1.srt", Symbols.subtitles_rounded),
          ("Part2.mp3", Symbols.headphones_rounded),
        ],
      ),
      (
        "NovelName",
        [
          ("cover.jpg", Symbols.image_rounded),
          ("NovelName.epub", Symbols.book_rounded),
          ("Novel.azw3", Symbols.book_rounded),
          ("Novel.mobi", Symbols.book_rounded),
          ("Novel.fb2", Symbols.book_rounded),
          ("Novel.txt", Symbols.book_rounded),
        ],
      ),
    ],
  );

  List<Widget> rows((String, Object) item, int level) {
    final (name, inside) = item;
    return [
      Row(
        children: [
          if (level > 0) ...[
            SizedBox(width: ShioriSpace.s24 * (level - 1)),
            const Icon(Symbols.subdirectory_arrow_right_rounded, fill: 1),
          ],
          if (inside is IconData)
            Icon(inside)
          else
            const Icon(Symbols.folder_rounded, fill: 1),
          const SizedBox(width: ShioriSpace.s4),
          Flexible(child: Text(name)),
        ],
      ),
      if (inside is List<(String, Object)>)
        for (final child in inside) ...rows(child, level + 1),
    ];
  }

  showDialog(
    context: context,
    builder: (context) => ShioriDialog(
      title: context.l10n.local_folder_structure,
      content: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: context.height(0.6)),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rows(data, 0),
          ),
        ),
      ),
      actions: [
        ShioriButton.quiet(
          label: MaterialLocalizations.of(context).closeButtonLabel,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    ),
  );
}
