import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_added.dart';
import 'package:mangayomi/modules/settings/browse/add_repository_dialog.dart';
import 'package:mangayomi/modules/settings/browse/repositories.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class RepositoryEntry extends ChangeNotifier {
  RepositoryEntry(this._container);

  final ProviderContainer _container;
  final field = TextEditingController();
  bool _left = false;

  bool adding = false;
  String? error;

  void typed(String _) {
    error = null;
    notifyListeners();
  }

  Future<void> add(AppLocalizations l10n) async {
    final address = repositoryAddress(field.text);
    adding = address != null;
    error = adding || field.text.trim().isEmpty
        ? null
        : l10n.invalid_url_format;
    notifyListeners();
    if (address == null) return;
    final (:added, error: failure) = await addRepositoryAt(
      _container,
      l10n,
      address,
    );
    if (!_left) {
      adding = false;
      error = failure;
      if (added != null) field.clear();
      notifyListeners();
    } else if (added != null) {
      sayRepositoryAdded(
        _container,
        l10n,
        kinds: added.kinds,
        runHere: added.runsHere,
      );
    } else {
      botToast(failure!);
    }
  }

  @override
  void dispose() {
    _left = true;
    field.dispose();
    super.dispose();
  }
}

class OnboardingRepositories extends ConsumerWidget {
  const OnboardingRepositories({
    super.key,
    required this.entry,
    required this.added,
  });

  final RepositoryEntry entry;
  final List<Repo> added;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (isTv)
        ShioriSettingRow(
          icon: Symbols.extension_rounded,
          title: context.l10n.add_repository,
          arrow: true,
          autofocus: true,
          onTap: () => showAddRepoDialog(context, showable: false),
        )
      else ...[
        _field(context, ref),
        const SizedBox(height: ShioriSpace.s12),
      ],
      for (final repo in added) _row(context, ref, repo),
    ],
  );

  Widget _field(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final address = repositoryAddress(entry.field.text);
    final known = address != null && isRepositoryAdded(ref, address);
    void add() {
      if (address != null) FocusScope.of(context).unfocus();
      entry.add(l10n);
    }

    return TextField(
      controller: entry.field,
      autocorrect: false,
      readOnly: entry.adding,
      keyboardType: TextInputType.url,
      textInputAction: TextInputAction.go,
      scrollPadding: const EdgeInsets.all(ShioriSpace.s48),
      onChanged: entry.typed,
      onSubmitted: (_) => add(),
      decoration: pasteDecoration(
        InputDecoration(
          labelText: l10n.repo_url,
          hintText: l10n.repo_url_hint,
          errorText: entry.error ?? (known ? l10n.repo_already_exists : null),
          errorMaxLines: 3,
        ),
        entry.field,
        onPasted: entry.typed,
        enabled: !entry.adding,
        trailing: entry.adding
            ? const Padding(
                padding: EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
                child: ShioriLoading.inline(),
              )
            : address == null || known
            ? const SizedBox(width: ShioriSpace.s12)
            : Padding(
                padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s8),
                child: ShioriButton(
                  label: l10n.add,
                  dense: true,
                  onPressed: add,
                ),
              ),
      ),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, Repo repo) {
    final l10n = context.l10n;
    final contents = ref.watch(repositoryContentsProvider(repo.jsonUrl));
    final empty = contents.sources.isEmpty;
    final busy =
        empty && (entry.adding || ref.watch(readingReposProvider).isNotEmpty);
    final silent = ref.watch(unansweredReposProvider).contains(repo.jsonUrl);
    return OnboardingAdded(
      title: repositoryName(l10n, repo),
      subtitle: busy
          ? null
          : empty && !silent && !mihonRuntimeAvailable
          ? l10n.mihon_not_on_ios
          : [
              repositoryBrings(l10n, contents),
              if (silent) l10n.repository_not_answering,
            ].join(' · '),
      busy: busy,
      warn: empty || silent,
      onRemove: () => removeRepository(ref, repo),
    );
  }
}
