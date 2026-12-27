import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/open_messages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ChapterLoading extends StatelessWidget {
  const ChapterLoading(this.chapter, {super.key, this.label});

  final Chapter? chapter;
  final String? label;

  @override
  Widget build(BuildContext context) => ComingFileBuilder(
    chapter: chapter,
    builder: (context, coming) => ShioriLoading(label: coming ?? label),
  );
}

class ComingFileBuilder extends StatelessWidget {
  const ComingFileBuilder({
    super.key,
    required this.chapter,
    required this.builder,
  });

  final Chapter? chapter;
  final Widget Function(BuildContext context, String? coming) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: filesComing,
    builder: (context, coming, _) =>
        builder(context, switch (coming[chapter?.id]) {
          final file? => comingFileText(context.l10n, file.path, file.size),
          null => null,
        }),
  );
}
