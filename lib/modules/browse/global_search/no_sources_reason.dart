import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/browse/show_extensions.dart';
import 'package:mangayomi/modules/settings/settings_pages.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum NoSourcesReason { noneInstalled, allHidden, nonePinned, allNsfw }

NoSourcesReason noSourcesReason({
  required int installed,
  required bool pinnedOnly,
  required bool hidden,
}) {
  if (installed == 0) {
    return hidden ? NoSourcesReason.allHidden : NoSourcesReason.noneInstalled;
  }
  if (pinnedOnly) return NoSourcesReason.nonePinned;
  return NoSourcesReason.allNsfw;
}

class NoSourcesState extends ConsumerWidget {
  const NoSourcesState({
    super.key,
    required this.itemType,
    required this.installed,
    required this.pinnedOnly,
  });

  final ItemType itemType;
  final int installed;
  final bool pinnedOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final reason = noSourcesReason(
      installed: installed,
      pinnedOnly: pinnedOnly,
      hidden: sourceRepository.anyHidden(itemType),
    );
    final (String message, String? hint) = switch (reason) {
      NoSourcesReason.noneInstalled => (
        l10n.global_search_no_sources(itemType.localized(l10n)),
        l10n.global_search_no_sources_hint,
      ),
      NoSourcesReason.allHidden => (l10n.sources_all_hidden, null),
      NoSourcesReason.nonePinned => (
        l10n.global_search_only_pinned(installed),
        l10n.global_search_only_pinned_hint,
      ),
      NoSourcesReason.allNsfw => (
        l10n.global_search_all_nsfw,
        l10n.global_search_all_nsfw_hint,
      ),
    };
    return ShioriEmptyState(
      mood: ShioriMood.worried,
      title: message,
      message: hint,
      actionLabel: switch (reason) {
        NoSourcesReason.noneInstalled => l10n.show_extensions,
        NoSourcesReason.allHidden => l10n.filter,
        _ => l10n.settings,
      },
      onAction: switch (reason) {
        NoSourcesReason.noneInstalled => () => showExtensionsPage(
          ref,
          context,
          itemType,
        ),
        NoSourcesReason.allHidden => () => context.push(
          '/sourceFilter',
          extra: itemType,
        ),
        _ => () => context.push(SettingsPage.sources.route),
      },
    );
  }
}
