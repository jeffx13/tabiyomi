import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/updates/providers/new_updates_provider.dart';
import 'package:mangayomi/providers/installed_sources_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/utils/item_type_filters.dart';
import 'package:shiori/shiori.dart';

Widget _counted(int count, Widget icon) => count == 0
    ? icon
    : MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Badge(label: Text('$count'), child: icon),
      );

class ExtensionBadgeWidget extends ConsumerWidget {
  const ExtensionBadgeWidget({super.key, required this.icon});

  final Widget icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var count = 0;
    for (final type in visibleItemTypes(ref.watch(hideItemsStateProvider))) {
      count += ref.watch(extensionUpdateCountProvider(type));
    }
    return _counted(count, icon);
  }
}

class UpdatesBadgeWidget extends ConsumerWidget {
  const UpdatesBadgeWidget({super.key, required this.icon});

  final Widget icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(hideItemsStateProvider).contains('/updates')
      ? icon
      : _counted(ref.watch(updatesBadgeProvider), icon);
}

final _failedDownloads = StreamProvider.autoDispose<int>(
  (_) => downloadRepository.watchFailed(),
);

class MoreBadgeWidget extends ConsumerWidget {
  const MoreBadgeWidget({super.key, required this.icon});

  final Widget icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(hideItemsStateProvider).contains('/updates')) {
      final news = ref.watch(updatesBadgeProvider);
      if (news > 0) return _counted(news, icon);
    }
    final failed = ref.watch(_failedDownloads).value ?? 0;
    return failed == 0
        ? icon
        : Semantics(
            label: context.l10n.n_failed(failed),
            child: Badge(smallSize: ShioriSpace.s8, child: icon),
          );
  }
}
