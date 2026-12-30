import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/browse/extension/widgets/update_extension.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/utils.dart' show getSource;
import 'package:mangayomi/utils/web_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

bool _asking = false;

Future<bool> novelOpens(NavigatorState root, Chapter chapter) async {
  if (chapter.manga.value!.isLocalArchive == true ||
      (chapter.archivePath ?? '').isNotEmpty) {
    return true;
  }
  if (_asking) return false;
  _asking = true;
  try {
    final container = ProviderScope.containerOf(root.context, listen: false);
    Future<void> ask() async {
      final (text, _) = await container.refresh(
        getHtmlContentProvider(chapter: chapter).future,
      );
      textAtHand = (id: chapter.id!, text: text);
    }

    final asked = ask();
    final quick = await asked
        .then<Object?>((_) => true, onError: (Object error) => error)
        .timeout(const Duration(milliseconds: 250), onTimeout: () => null);
    if (quick == true) return true;
    if (!root.mounted) return false;
    return await _show(
      root.context,
      _Refused(
        chapter: chapter,
        error: quick,
        asked: quick == null ? asked : null,
        ask: ask,
      ),
    );
  } finally {
    _asking = false;
  }
}

Future<bool> showRefusedChapter(
  BuildContext context,
  Chapter chapter,
  Object error,
) => _show(context, _Refused(chapter: chapter, error: error));

Future<bool> _show(BuildContext context, _Refused refused) async =>
    await showDialog<bool>(context: context, builder: (_) => refused) ?? false;

class _Refused extends StatefulWidget {
  const _Refused({required this.chapter, this.error, this.asked, this.ask});

  final Chapter chapter;

  final Object? error;
  final Future<void>? asked;

  final Future<void> Function()? ask;

  @override
  State<_Refused> createState() => _RefusedState();
}

class _RefusedState extends State<_Refused> {
  late Object? _error = widget.error;

  @override
  void initState() {
    super.initState();
    if (widget.asked case final asked?) unawaited(_wait(asked));
  }

  Future<void> _wait(Future<void> asked) async {
    try {
      await asked;
    } catch (error) {
      if (mounted) setState(() => _error = error);
      return;
    }
    if (mounted) _close(true);
  }

  void _again() {
    final ask = widget.ask;
    if (ask == null) return _close(true);
    setState(() => _error = null);
    unawaited(_wait(ask()));
  }

  void _close(bool opens) {
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.pop(context, opens);
    }
  }

  Future<void> _openPage(Map<String, dynamic> page) async {
    await context.push('/mangawebview', extra: page);
    await ChapterCache().removeText(widget.chapter);
    if (mounted) _again();
  }

  Widget? _wayOn(Object error) {
    final l10n = context.l10n;
    if (checkOf(error) case final check?) {
      return ShioriButton(
        label: l10n.site_check_open,
        onPressed: () => unawaited(siteChecks.open(check)),
      );
    }
    final manga = widget.chapter.manga.value!;
    switch (sourceProblem(error)) {
      case SourceProblem.extension ||
          SourceProblem.empty ||
          SourceProblem.pageMissing:
        return updateSourceAction(
          getSource(
            manga.lang!,
            manga.source!,
            manga.sourceId,
            installedOnly: true,
          ),
          onUpdated: _again,
        );
      case SourceProblem.refused || SourceProblem.browserCheck when hasWebView:
        if (buildWebViewData(widget.chapter) case final page?) {
          return ShioriButton(
            label: l10n.webview,
            onPressed: () => _openPage(page),
          );
        }
      default:
    }
    return ShioriButton(label: l10n.retry, onPressed: _again);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final chapter = widget.chapter;
    final title = nameOfChapter(chapter, chapter.manga.value, l10n);
    final error = _error;
    if (error == null) {
      return ShioriDialog(
        title: title,
        content: ShioriLoading(label: l10n.loading),
        actions: [
          ShioriButton.quiet(
            label: l10n.cancel,
            onPressed: () => _close(false),
          ),
        ],
      );
    }
    final (:text, :advice) = refusalInWords(l10n, error);
    final tokens = context.shiori;
    return AfterSiteCheck(
      url: checkOf(error),
      again: _again,
      says: true,
      child: ShioriDialog(
        title: title,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: ShioriSpace.s8,
          children: [
            Text(text, style: TextStyle(color: tokens.color.fg)),
            if (advice != null) Text(advice),
          ],
        ),
        actions: [
          ShioriButton.quiet(label: l10n.close, onPressed: () => _close(false)),
          ?_wayOn(error),
        ],
      ),
    );
  }
}
