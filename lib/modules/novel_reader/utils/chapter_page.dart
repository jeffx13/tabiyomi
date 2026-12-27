import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/external_browser.dart';
import 'package:mangayomi/services/web_chapter_html.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openChapterPage(BuildContext context, Chapter chapter) async {
  final manga = chapter.manga.value!;
  final source = getSource(
    manga.lang!,
    manga.source!,
    manga.sourceId,
    installedOnly: true,
  );
  if (source == null) {
    botToast(context.l10n.source_not_installed_named(manga.source ?? ''));
    return;
  }
  final page = chapterPageUrl(source.baseUrl, chapter.url);
  await ExternalBrowser.open('${page ?? chapter.url}');
}
