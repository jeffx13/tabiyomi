import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:shiori/shiori.dart';

/// Any repo can use the same extension id, so ask first
Future<bool> confirmExtensionUpdate(BuildContext context, Source source) async {
  if (!hasUpdate(source) || !isForeignUpdate(source)) return true;
  return showShioriConfirm(
    context,
    title: context.l10n.update_from_other_repo,
    message: context.l10n.update_from_other_repo_msg(
      source.name ?? '',
      repoLabel(source.repo, source.updateRepo),
      source.versionLast ?? '',
      repoLabel(source.updateRepo, source.repo),
    ),
    confirmLabel: context.l10n.update,
  );
}

final extensionsInstalling = ValueNotifier<Map<int, Future<void>>>(const {});

Future<void> fetchExtension(ProviderContainer container, Source source) {
  final id = source.id!;
  if (extensionsInstalling.value[id] case final running?) return running;
  final running = Future.microtask(() async {
    try {
      final provider = fetchItemSourcesListProvider(
        id: id,
        reFresh: true,
        itemType: source.itemType,
      );
      container.invalidate(provider);
      await container.read(provider.future);
    } catch (e, stack) {
      toastError(e, stack: stack, source: 'extension install');
    } finally {
      extensionsInstalling.value = {...extensionsInstalling.value}
        ..removeWhere((key, _) => key == id);
    }
  });
  extensionsInstalling.value = {...extensionsInstalling.value, id: running};
  return running;
}

Future<bool> updateSource(BuildContext context, Source source) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await confirmExtensionUpdate(context, source) || !context.mounted) {
    return false;
  }
  await fetchExtension(container, source);
  final now = sourceRepository.getById(source.id!);
  return now != null && !hasUpdate(now);
}

Widget? updateSourceAction(Source? source, {required VoidCallback onUpdated}) =>
    source == null || !hasUpdate(source)
    ? null
    : _UpdateSourceButton(source: source, onUpdated: onUpdated);

class _UpdateSourceButton extends StatefulWidget {
  const _UpdateSourceButton({required this.source, required this.onUpdated});

  final Source source;
  final VoidCallback onUpdated;

  @override
  State<_UpdateSourceButton> createState() => _UpdateSourceButtonState();
}

class _UpdateSourceButtonState extends State<_UpdateSourceButton> {
  var _busy = false;

  Future<void> _update() async {
    final onUpdated = widget.onUpdated;
    setState(() => _busy = true);
    final done = await updateSource(context, widget.source);
    if (mounted) setState(() => _busy = false);
    if (done) onUpdated();
  }

  @override
  Widget build(BuildContext context) => ShioriButton(
    label: context.l10n.update_named(widget.source.name ?? ''),
    icon: Symbols.download_rounded,
    onPressed: _busy ? null : _update,
  );
}
