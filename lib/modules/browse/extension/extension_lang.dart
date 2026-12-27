import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/modules/browse/extension/widgets/extension_lang_list_tile_widget.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:go_router/go_router.dart';

class ExtensionsLang extends ConsumerWidget {
  final ItemType itemType;
  const ExtensionsLang({required this.itemType, super.key});

  void _setAll(bool on) => sourceRepository.change(
    sourceRepository.getByItemType(itemType),
    (s) => s.isActive = on,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.filter_languages),
        actions: [
          ShioriMenuButton(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            items: [
              ShioriMenuItem(
                label: l10n.enable_all,
                icon: Symbols.check_box_rounded,
                onSelected: () => _setAll(true),
              ),
              ShioriMenuItem(
                label: l10n.disable_all,
                icon: Symbols.check_box_outline_blank_rounded,
                onSelected: () => _setAll(false),
              ),
            ],
          ),
        ],
      ),
      body: StreamBuilder(
        stream: sourceRepository.watchByItemType(itemType),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const ShioriLoading();
          final List<Source> entries = snapshot.data!;
          final languages = {for (final e in entries) e.lang!.toLowerCase()}
              .toList();
          if (languages.isEmpty) {
            return ShioriEmptyState(
              mood: ShioriMood.smiling,
              title: l10n.no_result,
              actionLabel: l10n.manage_repositories,
              onAction: () => context.push('/SourceRepositories'),
            );
          }

          languages.sort((a, b) => a.compareTo(b));
          return SuperListView.builder(
            padding: pageInsets(context),
            itemCount: languages.length,
            itemBuilder: (context, index) {
              final lang = languages[index];
              return ExtensionLangListTileWidget(
                lang: lang,
                onChanged: (on) => sourceRepository.change(
                  entries.where((s) => s.lang!.toLowerCase() == lang),
                  (s) => s.isActive = on,
                ),
                value: entries
                    .where(
                      (element) =>
                          element.lang!.toLowerCase() == lang.toLowerCase() &&
                          element.isActive!,
                    )
                    .isNotEmpty,
              );
            },
          );
        },
      ),
    );
  }
}
