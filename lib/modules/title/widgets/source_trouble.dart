import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/browse/extension/widgets/update_extension.dart';
import 'package:mangayomi/modules/title/detail_overflow_actions.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class SourceTroubleLine extends StatelessWidget {
  const SourceTroubleLine({
    super.key,
    required this.manga,
    required this.trouble,
    required this.onTap,
    this.focusNode,
  });

  final Manga manga;
  final UpdateError trouble;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    Widget icon(IconData icon, Color color) => Icon(
      icon,
      size: tokens.scaled(14),
      color: color,
      applyTextScaling: true,
    );
    return Semantics(
      button: true,
      child: InkWell(
        focusNode: focusNode,
        borderRadius: BorderRadius.circular(ShioriShape.badge),
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: ShioriSpace.s4,
          children: [
            icon(Symbols.error_rounded, tokens.color.error.foreground),
            Flexible(
              child: WholeText(
                _words(context.l10n, manga, trouble),
                style: tokens.text.meta.copyWith(
                  color: tokens.color.fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            icon(Symbols.chevron_right_rounded, tokens.color.fgMuted),
          ],
        ),
      ),
    );
  }
}

void showSourceTrouble(
  BuildContext page,
  WidgetRef ref,
  Manga manga,
  UpdateError trouble, {
  required VoidCallback onRetry,
}) {
  final ways = _ways(page, ref, manga, trouble, onRetry);
  showShioriSheet<void>(
    page,
    title: _words(page.l10n, manga, trouble),
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ShioriSpace.s16,
            0,
            ShioriSpace.s16,
            ShioriSpace.s8,
          ),
          child: _Told(manga: manga, trouble: trouble),
        ),
        for (final (i, (:icon, :label, :onTap)) in ways.indexed)
          ShioriSettingRow(
            autofocus: i == 0,
            icon: icon,
            title: label,
            onTap: () {
              Navigator.pop(context);
              onTap();
            },
          ),
      ],
    ),
  );
}

List<({IconData icon, String label, VoidCallback onTap})> _ways(
  BuildContext context,
  WidgetRef ref,
  Manga manga,
  UpdateError trouble,
  VoidCallback onRetry,
) {
  final l10n = context.l10n;
  final source = getSource(
    manga.lang!,
    manga.source!,
    manga.sourceId,
    installedOnly: true,
  );
  final change = (
    icon: Symbols.swap_horiz_rounded,
    label: l10n.change_source,
    onTap: () => changeSourceOf(context, manga),
  );
  final gone = _gone(trouble);
  return [
    if (trouble.check case final check? when hasWebView)
      (
        icon: Symbols.shield_person_rounded,
        label: l10n.site_check_open,
        onTap: () async {
          await siteChecks.open(check);
          onRetry();
        },
      ),
    if (source != null && hasUpdate(source))
      (
        icon: Symbols.download_rounded,
        label: l10n.update_named(source.name ?? ''),
        onTap: () async {
          if (await updateSource(context, ref, source)) onRetry();
        },
      ),
    if (gone) change,
    (icon: Symbols.refresh_rounded, label: l10n.retry, onTap: onRetry),
    if (!gone) change,
    if (hasWebView && trouble.check == null)
      (
        icon: Symbols.public_rounded,
        label: l10n.source_check_open_web,
        onTap: () => openTitleWebsite(context, manga),
      ),
  ];
}

SourceProblem _problemOf(UpdateError trouble) =>
    SourceProblem.values.asNameMap()[trouble.problem] ??
    SourceProblem.extension;

bool _gone(UpdateError trouble) => const {
  SourceProblem.pageMissing,
  SourceProblem.empty,
}.contains(_problemOf(trouble));

bool _silent(UpdateError trouble) => const {
  SourceProblem.siteDown,
  SourceProblem.timedOut,
  SourceProblem.noConnection,
  SourceProblem.siteNotFound,
}.contains(_problemOf(trouble));

String _words(AppLocalizations l10n, Manga manga, UpdateError trouble) {
  final name = manga.source ?? '';
  if (_silent(trouble)) return l10n.failed_not_answering(name);
  return switch (_problemOf(trouble)) {
    SourceProblem.browserCheck => l10n.site_check_title(name),
    SourceProblem.pageMissing => l10n.source_lacks_title(name),
    SourceProblem.empty =>
      manga.itemType == ItemType.anime
          ? l10n.source_lists_no_episodes
          : l10n.source_lists_no_chapters,
    final problem => problem.text(l10n),
  };
}

String? _advice(AppLocalizations l10n, Manga manga, UpdateError trouble) {
  if (_silent(trouble)) return l10n.failed_not_answering_advice;
  if (_gone(trouble)) {
    return manga.itemType == ItemType.anime
        ? l10n.source_lacks_title_episodes
        : l10n.source_lacks_title_chapters;
  }
  final problem = _problemOf(trouble);
  return problem == SourceProblem.browserCheck
      ? l10n.site_check_advice
      : problem.advice(l10n);
}

class _Told extends ConsumerWidget {
  const _Told({required this.manga, required this.trouble});

  final Manga manga;
  final UpdateError trouble;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final loaded = manga.lastUpdate ?? 0;
    final advice = _advice(l10n, manga, trouble);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ShioriSpace.s4,
      children: [
        if (advice != null)
          Text(
            advice,
            style: tokens.text.body.copyWith(color: tokens.color.fg),
          ),
        Text(
          [
            if (loaded > 0)
              l10n.last_loaded(
                dateFormat('$loaded', ref: ref, context: context),
              ),
            if (trouble.at case final at?)
              l10n.source_check_last(
                dateWithHour('$at', ref: ref, context: context),
              ),
            if (trouble.status case final status? when trouble.check == null)
              'HTTP\u00a0$status',
          ].join(' · '),
          style: tokens.caption,
        ),
      ],
    );
  }
}
