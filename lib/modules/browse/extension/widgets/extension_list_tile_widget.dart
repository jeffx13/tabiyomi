import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/extension/widgets/update_extension.dart';
import 'package:mangayomi/modules/browse/sources/widgets/source_list_tile.dart';
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart';
import 'package:mangayomi/modules/widgets/tv_row_button.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/services/get_source_baseurl.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ExtensionListTileWidget extends ConsumerWidget {
  final Source source;
  const ExtensionListTileWidget({super.key, required this.source});

  bool get _isLoading => extensionsInstalling.value.containsKey(source.id);

  bool get _updateAvailable => hasUpdate(source);

  bool get _sourceNotEmpty =>
      source.sourceCode != null && source.sourceCode!.isNotEmpty;

  Future<void> _handleSourceFetch(BuildContext context, WidgetRef ref) async {
    if (!await confirmExtensionUpdate(context, source)) return;
    if (!context.mounted) return;
    final l10n = context.l10n;
    final installing = !_sourceNotEmpty;
    await fetchExtension(ref, source);
    if (installing) _offerToOpen(source, l10n);
  }

  void _offerToOpen(Source listing, AppLocalizations l10n) {
    final installed = sourceRepository.getById(listing.id!);
    if (installed == null || !(installed.isAdded ?? false)) return;
    botToast(
      l10n.extension_installed(installed.name ?? ''),
      actions: [
        ShioriToastAction(l10n.open, () {
          final context = navigatorKey.currentContext;
          if (context == null || !context.mounted) return;
          openSource(context, installed, installed.itemType, latest: false);
        }),
      ],
    );
  }

  void _onMainTap(BuildContext context, WidgetRef ref) {
    if (_isLoading) return;
    if (_sourceNotEmpty) {
      context.push('/extension_detail', extra: source);
    } else {
      _handleSourceFetch(context, ref);
    }
  }

  void _onActionTap(BuildContext context, WidgetRef ref) {
    if (_isLoading) return;
    if (!_updateAvailable && _sourceNotEmpty) {
      context.push('/extension_detail', extra: source);
    } else {
      _handleSourceFetch(context, ref);
    }
  }

  IconData get _actionIcon => !_sourceNotEmpty
      ? Symbols.download_rounded
      : _updateAvailable
      ? Symbols.system_update_alt_rounded
      : Symbols.settings_rounded;

  Widget _icon() => SourceIcon(iconUrl: source.iconUrl);

  Widget _meta(BuildContext context) {
    final tokens = context.shiori;
    final repo = source.repo?.name;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: ShioriSpace.s4,
        children: [
          Text(
            [
              languageName(context, source.lang!.toLowerCase()),
              source.version!,
              ?repo,
            ].join(' · '),
            style: tokens.caption,
          ),
          if (source.isNsfw ?? false)
            EntryBadgeChip(label: 'NSFW', tone: tokens.color.error),
          if (_updateAvailable && isForeignUpdate(source))
            EntryBadgeChip(
              label: context.l10n.update_from_repo(
                repoLabel(source.updateRepo, source.repo),
              ),
              tone: tokens.color.newChapter,
            ),
          if (source.isObsolete ?? false)
            EntryBadgeChip(
              label: shioriUpperCase(context, context.l10n.obsolete),
              tone: tokens.color.offline,
            ),
        ],
      ),
    );
  }

  Widget _buildTrailingButton(
    BuildContext context,
    WidgetRef ref,
    String label,
  ) {
    return _isLoading
        ? const Padding(
            padding: EdgeInsets.all(ShioriSpace.s12),
            child: ShioriLoading.inline(),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: label,
                onPressed: () => _onActionTap(context, ref),
                icon: Icon(_actionIcon),
              ),
              if (_sourceNotEmpty)
                IconButton(
                  tooltip: context.l10n.uninstall,
                  onPressed: () => confirmUninstall(context, source),
                  icon: const Icon(Symbols.delete_rounded),
                ),
            ],
          );
  }

  Widget _buildTvRow(BuildContext context, WidgetRef ref, String label) {
    return TvListRow(
      children: [
        Expanded(
          child: TvRowButton(
            onTap: () => _onMainTap(context, ref),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ShioriSpace.s12,
                vertical: ShioriSpace.s8,
              ),
              child: Row(
                children: [
                  _icon(),
                  const SizedBox(width: ShioriSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          source.name!,
                          style: context.shiori.text.body,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        _meta(context),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: ShioriSpace.s8),
        if (_isLoading)
          const Padding(
            padding: EdgeInsets.all(ShioriSpace.s12),
            child: ShioriLoading.inline(),
          )
        else ...[
          TvRowButton(
            onTap: () => _onActionTap(context, ref),
            child: Padding(
              padding: const EdgeInsets.all(ShioriSpace.s12),
              child: Icon(_actionIcon, size: 24, semanticLabel: label),
            ),
          ),
          if (_sourceNotEmpty) ...[
            const SizedBox(width: ShioriSpace.s8),
            TvRowButton(
              onTap: () => confirmUninstall(context, source),
              child: Padding(
                padding: const EdgeInsets.all(ShioriSpace.s12),
                child: Icon(
                  Symbols.delete_rounded,
                  size: 24,
                  semanticLabel: context.l10n.uninstall,
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: extensionsInstalling,
    builder: (context, _) => _build(context, ref),
  );

  Widget _build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    final buttonLabel = !_sourceNotEmpty
        ? l10n.install
        : _updateAvailable
        ? l10n.update
        : l10n.settings;

    if (isTv) return _buildTvRow(context, ref, buttonLabel);

    return ListTile(
      onTap: _isLoading ? null : () => _onMainTap(context, ref),
      contentPadding: const EdgeInsetsDirectional.only(
        start: ShioriSpace.s16,
        end: ShioriSpace.s4,
      ),
      leading: _icon(),
      title: Text(source.name!),
      subtitle: _meta(context),
      trailing: _buildTrailingButton(context, ref, buttonLabel),
    );
  }
}

Future<bool> confirmUninstall(BuildContext context, Source source) async {
  final l10n = context.l10n;
  final confirmed = await showShioriConfirm(
    context,
    title: source.name!,
    message:
        '${l10n.uninstall_extension(source.name!)}\n\n'
        '${l10n.uninstall_extension_detail}',
    confirmLabel: l10n.uninstall,
    destructive: true,
  );
  if (confirmed && context.mounted) {
    final addresses = {
      source.baseUrl,
      ProviderScope.containerOf(
        context,
        listen: false,
      ).read(sourceBaseUrlProvider(source: source)),
    };
    final others = [
      for (final other in sourceRepository.getAdded())
        if (other.id != source.id) other.baseUrl,
    ];
    unawaited(sourceRepository.uninstall(source));
    unawaited(() async {
      for (final address in addresses) {
        await MClient.signOutUnlessShared(address, others);
      }
    }());
  }
  return confirmed;
}
