import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_controls.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_kinds.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_local_folder_section.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_repositories.dart';
import 'package:shiori/shiori.dart';

class OnboardingLibrariesStep extends StatelessWidget {
  const OnboardingLibrariesStep({
    super.key,
    required this.libraries,
    required this.onLibraryToggled,
    required this.onRestore,
    required this.onPair,
  });

  final Set<ItemType> libraries;
  final ValueChanged<ItemType> onLibraryToggled;
  final VoidCallback onRestore;
  final VoidCallback onPair;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        OnboardingKinds(chosen: libraries, onTap: onLibraryToggled),
        const SizedBox(height: ShioriSpace.s24),
        OnboardingRestore(onRestore: onRestore, onPair: onPair),
      ],
    );
  }
}

class OnboardingRepositoryStep extends StatelessWidget {
  const OnboardingRepositoryStep({
    super.key,
    required this.entry,
    required this.added,
    required this.foldersBefore,
    required this.cameBack,
    required this.onOpened,
    required this.onRestore,
    required this.onPair,
  });

  final RepositoryEntry entry;
  final List<Repo> added;
  final List<LocalFolder> foldersBefore;

  final bool cameBack;
  final VoidCallback onOpened;
  final VoidCallback onRestore;
  final VoidCallback onPair;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OnboardingRepositories(entry: entry, added: added),
      OnboardingLocalFolderSection(before: foldersBefore, onOpened: onOpened),
      if (!cameBack) ...[
        const SizedBox(height: ShioriSpace.s16),
        OnboardingRestore(onRestore: onRestore, onPair: onPair),
      ],
    ],
  );
}
