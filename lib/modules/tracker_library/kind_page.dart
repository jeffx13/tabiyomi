import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class KindPage extends ConsumerWidget {
  const KindPage({
    super.key,
    this.title,
    required this.actions,
    required this.builder,
  });

  final String? title;
  final List<Widget> actions;
  final Widget Function(ItemType kind) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kinds = ref.watch(visibleKindsProvider);
    final kind = ref.watch(currentKindProvider);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: title != null,
        title: title == null ? null : Text(title!),
        actions: actions,
      ),
      body: Column(
        children: [
          if (kinds.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ShioriSpace.s16,
                vertical: ShioriSpace.s4,
              ),
              child: ShioriSegmentedControl<ItemType>(
                segments: [
                  for (final kind in kinds)
                    ShioriSegment(
                      value: kind,
                      label: kind.localized(context.l10n),
                    ),
                ],
                selected: kind,
                onSelected: ref.read(currentKindProvider.notifier).set,
              ),
            ),
          Expanded(child: builder(kind)),
        ],
      ),
    );
  }
}
