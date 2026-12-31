import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/browse/extension/widgets/update_extension.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/extension_update.dart' show hasUpdate;
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/utils/utils.dart' show getSource;
import 'package:mangayomi/utils/web_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

VoidCallback? _callOff;

Future<bool> chapterOpens(
  BuildContext context,
  Chapter chapter,
  Future<void> asked, {
  required VoidCallback again,
  ShioriToastAction? elsewhere,
}) async {
  _callOff?.call();
  final calledOff = Completer<bool>();
  void callOff() {
    if (!calledOff.isCompleted) calledOff.complete(false);
  }

  _callOff = callOff;
  final l10n = context.l10n;
  final router = GoRouter.of(context);
  final from = router.state.pageKey;
  void look() {
    if (router.state.pageKey != from) callOff();
  }

  router.routerDelegate.addListener(look);
  VoidCallback? loaded;
  final sign = Timer(
    const Duration(milliseconds: 250),
    () => loaded = standingLine(
      ValueNotifier(
        ShioriToastLine(
          icon: Symbols.hourglass_top_rounded,
          title: nameOfChapter(chapter, chapter.manga.value, l10n),
          detail: l10n.loading,
          runs: true,
          action: ShioriToastAction(l10n.cancel, callOff),
        ),
      ),
      everywhere: true,
    ),
  );
  try {
    return await Future.any([asked.then((_) => true), calledOff.future]);
  } catch (error) {
    if (context.mounted) {
      tellRefused(context, chapter, error, again: again, elsewhere: elsewhere);
    }
    return false;
  } finally {
    sign.cancel();
    loaded?.call();
    router.routerDelegate.removeListener(look);
    if (_callOff == callOff) _callOff = null;
  }
}

void tellRefused(
  BuildContext context,
  Chapter chapter,
  Object error, {
  required VoidCallback again,
  ShioriToastAction? elsewhere,
}) {
  final (:text, :advice) = refusalInWords(context.l10n, error);
  final check = checkOf(error);
  final leave = check == null
      ? null
      : siteChecks.waitFor(check, () {}, page: true);
  final way = check == null
      ? _wayOn(context, chapter, error, again) ?? elsewhere
      : ShioriToastAction(context.l10n.open, () async {
          await siteChecks.open(check);
          again();
        }, semanticLabel: context.l10n.site_check_open);
  botToast(
    text,
    detail: advice,
    tone: ShioriToastTone.error,
    actions: [?way],
    onClosed: leave,
  );
}

ShioriToastAction? _wayOn(
  BuildContext context,
  Chapter chapter,
  Object error,
  VoidCallback again,
) {
  final l10n = context.l10n;
  final manga = chapter.manga.value!;
  switch (sourceProblem(error)) {
    case SourceProblem.extension ||
        SourceProblem.empty ||
        SourceProblem.pageMissing:
      final source = getSource(
        manga.lang!,
        manga.source!,
        manga.sourceId,
        installedOnly: true,
      );
      if (source == null || !hasUpdate(source)) return null;
      return ShioriToastAction(l10n.update, () async {
        if (await updateSource(context, source)) again();
      }, semanticLabel: l10n.update_named(source.name ?? ''));
    case SourceProblem.refused || SourceProblem.browserCheck when hasWebView:
      if (buildWebViewData(chapter) case final page?) {
        return ShioriToastAction(l10n.webview, () async {
          await context.push('/mangawebview', extra: page);
          // The cached text may be the signed-out page
          await ChapterCache().removeText(chapter);
          again();
        });
      }
    default:
  }
  return ShioriToastAction(l10n.retry, again);
}
