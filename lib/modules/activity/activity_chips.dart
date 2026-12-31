import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/activity/activity_filters.dart';
import 'package:mangayomi/modules/activity/activity_part.dart';
import 'package:mangayomi/modules/history/history_feed.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/main_view/widgets/news_count.dart';
import 'package:mangayomi/modules/updates/providers/new_updates_provider.dart';
import 'package:mangayomi/modules/updates/updates_tab.dart';
import 'package:mangayomi/providers/history_filters_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ActivityChips extends ConsumerWidget {
  const ActivityChips({super.key, required this.part});

  final ActivityPart part;

  static bool shownIn(WidgetRef ref) =>
      !isTv && ref.watch(visibleKindsProvider).length > 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!shownIn(ref)) return const SizedBox.shrink();
    final l10n = context.l10n;
    final kind = ref.watch(activityKindProvider);
    final show = ref.read(activityKindProvider.notifier).show;
    final news = part == ActivityPart.updates
        ? ref.watch(updateBadgesProvider)
        : const <ItemType, int>{};
    return ChipTheme(
      data: ChipTheme.of(context).copyWith(
        labelPadding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s4),
      ),
      child: ShioriChips.line(
        children: [
          ChoiceChip(
            label: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension - 2 * ShioriSpace.s12,
              ),
              child: Text(l10n.all, textAlign: TextAlign.center),
            ),
            selected: kind == null,
            onSelected: (_) => show(null),
          ),
          for (final each in ref.watch(visibleKindsProvider))
            ChoiceChip(
              label: switch (news[each]) {
                null => Text(each.localized(l10n)),
                final count => Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: ShioriSpace.s4,
                  children: [Text(each.localized(l10n)), NewsCount(count)],
                ),
              },
              selected: each == kind,
              onSelected: (on) => show(on ? each : null),
            ),
          if (part == ActivityPart.history) const _UnfinishedChip(),
        ],
      ),
    );
  }
}

class _UnfinishedChip extends ConsumerWidget {
  const _UnfinishedChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = ref.watch(historyFiltersProvider);
    return FilterChip(
      label: Text(context.l10n.unfinished),
      selected: filters.unfinished == 1,
      onSelected: (on) => ref
          .read(historyFiltersProvider.notifier)
          .set(filters.copyWith(unfinished: on ? 1 : 0)),
    );
  }
}

void filterActivity(
  BuildContext context,
  WidgetRef ref, {
  required bool updates,
}) {
  final kinds = ref.read(activityKindsProvider);
  showActivityFilters(
    context,
    updates ? updateSources(kinds) : historySources(kinds),
    updates: updates,
  );
}

class ActivityFilterButton extends ConsumerWidget {
  const ActivityFilterButton({super.key, required this.updates});

  final bool updates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(
      (updates ? updatesFiltersProvider : historyFiltersProvider).select(
        (filters) => filters.isOn,
      ),
    );
    return IconButton(
      focusColor: tvIconFocusColor(context),
      tooltip: context.l10n.filter,
      isSelected: on,
      icon: Icon(
        Symbols.filter_list_rounded,
        color: on ? context.shiori.color.accentInk : null,
      ),
      onPressed: () => filterActivity(context, ref, updates: updates),
    );
  }
}

Color? tvIconFocusColor(BuildContext context) =>
    isTv ? context.shiori.color.accent.withValues(alpha: Alphas.tvFocus) : null;
