import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/browse/browse_screen.dart';
import 'package:mangayomi/modules/browse/providers/browse_initial_tab_provider.dart';
import 'package:mangayomi/modules/settings/browse/repositories.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:shiori/shiori.dart';

void sayRepositoryAdded(
  ProviderContainer container,
  AppLocalizations l10n, {
  required Set<ItemType> kinds,
  required bool runHere,
  bool showable = true,
}) {
  final hidden = container.read(hideItemsStateProvider);
  final kind = ItemType.values
      .where((t) => kinds.contains(t) && !hidden.contains(libraryRouteFor(t)))
      .firstOrNull;
  botToast(
    [l10n.repo_added, if (!runHere) l10n.mihon_not_on_ios].join('\n'),
    actions: [
      if (showable && runHere && kind != null)
        ShioriToastAction(l10n.show, () {
          container
              .read(browseInitialTabProvider.notifier)
              .request(BrowseTab(kind, BrowseTabKind.extensions));
          container.read(routerProvider).go('/browse');
        }),
    ],
  );
}

Future<void> showAddRepoDialog(BuildContext context, {bool showable = true}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _AddRepositoryDialog(showable: showable),
    );

class _AddRepositoryDialog extends ConsumerStatefulWidget {
  const _AddRepositoryDialog({required this.showable});

  final bool showable;

  @override
  ConsumerState<_AddRepositoryDialog> createState() =>
      _AddRepositoryDialogState();
}

class _AddRepositoryDialogState extends ConsumerState<_AddRepositoryDialog> {
  final _field = TextEditingController();
  String _url = '';
  bool _adding = false;
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _add(String address) async {
    final l10n = context.l10n;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _adding = true);
    final (added: info, :error) = await addRepositoryAt(
      container,
      l10n,
      address,
      wanted: () => mounted,
    );
    if (!mounted) return;
    if (info == null) {
      return setState(() {
        _adding = false;
        _error = error;
      });
    }
    sayRepositoryAdded(
      container,
      l10n,
      kinds: info.kinds,
      runHere: info.runsHere,
      showable: widget.showable,
    );
    Navigator.pop(context);
  }

  void _typed(String value) => setState(() {
    _url = value;
    _error = null;
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final address = repositoryAddress(_url);
    final add = _adding || address == null || isRepositoryAdded(ref, address)
        ? null
        : () => _add(address);
    return ShioriDialog(
      title: l10n.add_repository,
      content: TextFormField(
        // TV: autofocus opens a full-screen keyboard over the buttons
        autofocus: !isTv,
        keyboardType: TextInputType.url,
        controller: _field,
        onChanged: _typed,
        onFieldSubmitted: (_) => add?.call(),
        forceErrorText: _error,
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return l10n.url_cannot_be_empty;
          }
          final address = repositoryAddress(value);
          if (address == null) return l10n.invalid_url_format;
          return isRepositoryAdded(ref, address)
              ? l10n.repo_already_exists
              : null;
        },
        autovalidateMode: AutovalidateMode.onUserInteraction,
        decoration: pasteDecoration(
          InputDecoration(
            labelText: l10n.repo_url,
            hintText: l10n.repo_url_hint,
            errorMaxLines: 3,
          ),
          _field,
          onPasted: _typed,
        ),
      ),
      actions: [
        ShioriButton.quiet(
          label: l10n.cancel,
          onPressed: () => Navigator.pop(context),
        ),
        if (_adding)
          const Padding(
            padding: EdgeInsets.all(ShioriSpace.s8),
            child: ShioriLoading.inline(),
          )
        else
          ShioriButton(label: l10n.add, onPressed: add),
      ],
    );
  }
}
