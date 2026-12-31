import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/updates/update_errors_screen.dart';
import 'package:mangayomi/modules/widgets/notice_line.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/today_provider.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/library_updater.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

final _checkedAtProvider = StreamProvider.autoDispose<List<int>>(
  (ref) => settingsRepository
      .watch()
      .map((s) => s.libraryCheckedAt ?? const <int>[])
      .distinct(const ListEquality<int>().equals),
);

final _failedKindsProvider = Provider.autoDispose<List<ItemType>>(
  (ref) => [
    for (final manga in mangaRepository.getAllByIds([
      for (final error in ref.watch(updateErrorsProvider)) error.mangaId,
    ]).nonNulls)
      manga.itemType,
  ],
);

class UpdatesLine extends ConsumerWidget {
  const UpdatesLine({
    super.key,
    required this.kinds,
    required this.onCheck,
    this.onlyTrouble = false,
  });

  final List<ItemType> kinds;
  final VoidCallback onCheck;

  final bool onlyTrouble;

  String _when(BuildContext context, WidgetRef ref, int at) {
    final l10n = context.l10n;
    if (at == 0) return l10n.not_checked_yet;
    final then = DateTime.fromMillisecondsSinceEpoch(at);
    final now = DateTime.now();
    final ago = now.difference(then);
    if (ago.inMinutes < 1) return l10n.checked_just_now;
    if (ago.inHours < 1) {
      return l10n.checked_when(
        ago.inMinutes == 1
            ? l10n.n_minute_ago(1)
            : l10n.n_minutes_ago(ago.inMinutes),
      );
    }
    if (ago.inHours < 24) {
      return l10n.checked_when(
        ago.inHours == 1 ? l10n.n_hour_ago(1) : l10n.n_hours_ago(ago.inHours),
      );
    }
    if (DateUtils.isSameDay(then, DateTime(now.year, now.month, now.day - 1))) {
      return l10n.checked_yesterday;
    }
    return l10n.checked_when(
      dateFormat(
        '$at',
        ref: ref,
        context: context,
        useRelativeTimesTamps: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final quiet = tokens.text.row.copyWith(color: tokens.color.fgMuted);
    final strong = tokens.text.row.copyWith(
      color: tokens.color.fg,
      fontWeight: FontWeight.w700,
    );
    ref.watch(minuteProvider);
    final checking = ref.watch(libraryUpdateProvider);
    final failed = ref.watch(_failedKindsProvider).where(kinds.contains).length;
    if (onlyTrouble && failed == 0) return const SizedBox.shrink();
    final checked = ref.watch(_checkedAtProvider).value ?? const [];
    final at = [
      for (final kind in kinds)
        if (checked.elementAtOrNull(kind.index) case final at? when at > 0) at,
    ].minOrNull;
    return NoticeLine(
      boxed: true,
      said: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
          child: Text(
            checking ? l10n.source_check_asking : _when(context, ref, at ?? 0),
            style: quiet,
          ),
        ),
        if (failed > 0) ...[
          Text(' · ', style: quiet),
          Semantics(
            button: true,
            child: InkWell(
              onTap: () => Navigator.push(
                context,
                createRoute(page: UpdateErrorsScreen(kinds: kinds)),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: tokens.density.minTarget,
                  minWidth: tokens.density.minTarget,
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(l10n.n_failed(failed), style: strong),
                ),
              ),
            ),
          ),
        ],
      ],
      actions: [
        ShioriButton.quiet(
          label: l10n.check_now,
          onPressed: checking ? null : onCheck,
        ),
      ],
    );
  }
}
