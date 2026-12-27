import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/app_links/open_files.dart';
import 'package:mangayomi/modules/browse/browse_screen.dart';
import 'package:mangayomi/modules/browse/providers/browse_initial_tab_provider.dart';
import 'package:mangayomi/modules/browse/sourceless/missing_sources.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/unified_restore.dart';
import 'package:mangayomi/modules/onboarding/providers/onboarding_state_provider.dart';
import 'package:mangayomi/modules/onboarding/widgets/language_list.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_controls.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_layout.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_repositories.dart';
import 'package:mangayomi/modules/onboarding/widgets/onboarding_steps.dart';
import 'package:mangayomi/modules/settings/sync/device_sync/join_host.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:mangayomi/services/local_books/local_folder_providers.dart';
import 'package:mangayomi/services/local_books/local_titles.dart';
import 'package:mangayomi/services/sourceless_titles.dart';
import 'package:mangayomi/services/extension_update.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/item_type_filters.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Above the router's Navigator, so tooltips and dialogs need their own
    return Navigator(
      key: onboardingNavigatorKey,
      onGenerateRoute: (_) => PageRouteBuilder(
        pageBuilder: (_, _, _) => const _OnboardingBody(),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
    );
  }
}

class _OnboardingBody extends ConsumerStatefulWidget {
  const _OnboardingBody();

  @override
  ConsumerState<_OnboardingBody> createState() => _OnboardingScreenState();
}

enum _Step {
  language,
  libraries,
  repository;

  static _Step get first => isTv ? language : libraries;
}

class _OnboardingScreenState extends ConsumerState<_OnboardingBody>
    with WidgetsBindingObserver {
  final _words = GlobalKey();
  final _controls = GlobalKey();

  _Step _step = _Step.first;

  bool _forward = true;

  late final Set<ItemType> _libraries = isTv
      ? {ItemType.anime}
      : _shownLibraries();

  Set<ItemType> _shownLibraries() {
    final hidden = ref.read(hideItemsStateProvider);
    final shown = {
      for (final type in ItemType.values)
        if (!hidden.contains(libraryRouteFor(type))) type,
    };
    return shown.isEmpty ? {...ItemType.values} : shown;
  }

  late final RepositoryEntry _entry;

  late final List<Repo> _reposBefore;
  late final List<LocalFolder> _foldersBefore;

  List<Repo> get _added => [
    for (final repo in ref.read(allRepositoriesProvider))
      if (!_reposBefore.any((r) => isSameRepo(r, repo))) repo,
  ];

  Set<ItemType> get _addedKinds => {
    for (final type in ItemType.values)
      for (final repo in ref.read(extensionsRepoStateProvider(type)))
        if (_added.any((r) => isSameRepo(r, repo))) type,
  };

  bool _opened = false;

  bool get _hasSome =>
      _added.isNotEmpty ||
      _entry.adding ||
      _opened ||
      ref.read(localFoldersStateProvider).isNotEmpty;

  bool _cameBack = false;

  @override
  void initState() {
    super.initState();
    _entry = RepositoryEntry(ProviderScope.containerOf(context, listen: false))
      ..addListener(() => setState(() {}));
    _reposBefore = ref.read(allRepositoriesProvider);
    _foldersBefore = ref.read(localFoldersStateProvider);
    // Above the router, so PopScope and BackButtonListener miss Back
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(l10nLocaleStateProvider.notifier).adoptDeviceLocaleIfUnset();
        final invite = ref.read(linkedInviteProvider);
        if (invite != null) _pairWithLink(invite);
        final backup = ref.read(openedBackupProvider);
        if (backup != null) _restoreOpened(backup);
      }
    });
    if (isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyLibraries();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _entry.dispose();
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    if (await Navigator.of(context).maybePop()) return true;
    _back();
    return true;
  }

  /// Implicit animations assert on a zero duration
  Duration get _motion => ShioriMotion.reducedOf(context)
      ? const Duration(milliseconds: 1)
      : const Duration(milliseconds: 260);

  void _goTo(_Step step, {bool forward = true}) {
    // Unfocus, or the fading step keeps the TV remote's focus
    if (isTv) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _forward = forward;
      _step = step;
    });
  }

  void _next() {
    if (!isTv) _applyLibraries();
    _goTo(_Step.repository);
  }

  Future<void> _restore() async {
    if (await performRestore(context, ref) && mounted) _carryOn();
  }

  Future<void> _restoreOpened(String path) async {
    ref.read(openedBackupProvider.notifier).state = null;
    final restored = await restoreBackupFile(context, ref, path);
    await discardHandover(path);
    if (restored && mounted) _carryOn();
  }

  Future<void> _pair() async {
    final pair = canScanInvites ? scanInvite : pasteInvite;
    if (await pair(context, ref) && mounted) _carryOn();
  }

  Future<void> _pairWithLink(PairingInvite invite) async {
    ref.read(linkedInviteProvider.notifier).state = null;
    final paired = await joinHost(context, ref, invite, fromOutside: true);
    if (paired && mounted) _carryOn();
  }

  void _carryOn() {
    _cameBack = true;
    final needsNone = !mangaRepository.isLibraryEmpty() && _sourceless == 0;
    _hasAnyRepo || needsNone ? _leave() : _goTo(_Step.repository);
  }

  int get _sourceless =>
      sourcelessGroups().fold(0, (n, group) => n + group.titles.length);

  bool get _hasAnyRepo => ItemType.values.any(
    (type) => ref.read(extensionsRepoStateProvider(type)).isNotEmpty,
  );

  Future<void> _pickLanguage() async {
    final l10n = context.l10n;
    final picked = await showShioriChoice<Locale>(
      context,
      title: l10n.app_language,
      searchHint: l10n.search,
      noMatchesLabel: l10n.no_result,
      selected: ref.read(l10nLocaleStateProvider),
      options: [
        for (final locale in AppLocalizations.supportedLocales)
          ShioriChoice(locale, languageName(context, locale.toLanguageTag())),
      ],
    );
    if (picked != null && mounted) {
      ref.read(l10nLocaleStateProvider.notifier).setLocale(picked);
    }
  }

  void _back() {
    if (_step != _Step.first) _goTo(_Step.first, forward: false);
  }

  void _applyLibraries() {
    final hidden = ref.read(hideItemsStateProvider).toSet();
    for (final type in ItemType.values) {
      if (_libraries.contains(type)) {
        hidden.remove(libraryRouteFor(type));
      } else {
        hidden.add(libraryRouteFor(type));
      }
    }
    ref.read(hideItemsStateProvider.notifier).set(hidden.toList());
  }

  Future<void> _finish() async {
    if (_cameBack && _added.isNotEmpty) {
      final l10n = l10nLocalizations(context)!;
      if (sourcelessGroups().isNotEmpty) {
        await offerMissingSources(
          context,
          came: CameBack(
            title: l10n.missing_sources_title,
            summary: titlesInWords(l10n, mangaRepository.getFavorites()),
          ),
        );
      }
    }
    if (mounted) _leave();
  }

  void _leave() {
    if (!_cameBack &&
        !isTv &&
        _addedKinds.isNotEmpty &&
        !_addedKinds.any(_libraries.contains)) {
      _libraries.addAll(_addedKinds);
      _applyLibraries();
    }
    final kinds = visibleItemTypes(ref.read(hideItemsStateProvider));
    ItemType? first(bool Function(ItemType type) has) =>
        kinds.where(has).firstOrNull;
    final router = ref.read(routerProvider);
    final VoidCallback? open;
    if (first(_addedKinds.contains) case final type? when !_cameBack) {
      final tab = ref.read(browseInitialTabProvider.notifier);
      open = () {
        tab.request(BrowseTab(type, BrowseTabKind.extensions));
        router.go('/browse');
      };
    } else if (first(mangaRepository.hasFavoritesOfType) case final type?) {
      open = () => router.go(libraryRouteFor(type));
    } else if (first((t) => mangaRepository.getLocalByItemType(t).isNotEmpty)
        case final type?) {
      open = () => router
        ..go('/browse')
        ..push('/mangaHome', extra: (localSource(type), false));
    } else {
      open = null;
    }
    ref.read(onboardingCompletedStateProvider.notifier).complete();
    // The router can't open a page until the app is up
    if (open != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => open!());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(allRepositoriesProvider);
    ref.watch(localFoldersStateProvider);
    final l10n = l10nLocalizations(context)!;
    final theme = Theme.of(context);
    ref.listen(openedBackupProvider, (_, path) {
      if (path != null) _restoreOpened(path);
    });
    ref.listen(linkedInviteProvider, (_, invite) {
      if (invite != null) _pairWithLink(invite);
    });

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            _content(l10n, theme),
            if (_step != _Step.first)
              Align(
                alignment: AlignmentDirectional.topStart,
                child: Padding(
                  padding: EdgeInsets.all(isTv ? 12 : 4)
                      .add(tvOverscanHorizontalInsets(context)),
                  child: IconButton(
                    onPressed: _back,
                    tooltip: l10n.go_back,
                    icon: const BackButtonIcon(),
                  ),
                ),
              )
            else if (_step == _Step.libraries)
              Align(
                alignment:
                    OnboardingLayout.twoColumns(MediaQuery.sizeOf(context))
                    ? AlignmentDirectional.topStart
                    : AlignmentDirectional.topEnd,
                child: Padding(
                  padding: const EdgeInsets.all(ShioriSpace.s4),
                  child: MergeSemantics(
                    child: Semantics(
                      label: l10n.app_language,
                      child: ShioriButton.quiet(
                        icon: Symbols.language_rounded,
                        label: languageName(
                          context,
                          ref.watch(l10nLocaleStateProvider).toLanguageTag(),
                        ),
                        onPressed: _pickLanguage,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(AppLocalizations l10n, ThemeData theme) {
    final size = MediaQuery.sizeOf(context);
    final header = [
      Image.asset(
        appMarkAsset,
        height: isTv
            ? 96
            : size.height < 760 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.2
            ? 40
            : 64,
        color: theme.brightness == Brightness.light
            ? Colors.black
            : Colors.white,
        fit: BoxFit.contain,
      ),
      const SizedBox(height: ShioriSpace.s16),
      OnboardingStepDots(
        steps: 2,
        current: _step == _Step.first ? 0 : 1,
        duration: _motion,
      ),
      const SizedBox(height: ShioriSpace.s16),
      KeyedSubtree(key: _words, child: _switched(_stepWords(l10n))),
    ];
    List<Widget> controls(double listHeight) => [
      KeyedSubtree(
        key: _controls,
        child: _switched(_stepBody(l10n, listHeight)),
      ),
    ];
    final footer = [
      if (_step != _Step.repository) ...[
        ShioriButton(
          expand: true,
          onPressed: _next,
          label: l10n.onboarding_next,
        ),
        const SizedBox(height: ShioriSpace.s4),
      ],
      if (_step == _Step.repository && _hasSome)
        ShioriButton(expand: true, onPressed: _finish, label: l10n.go_on)
      else
        ShioriButton.quiet(onPressed: _finish, label: l10n.onboarding_skip),
      if (isTv && _step == _Step.repository && _added.isEmpty) ...[
        const SizedBox(height: ShioriSpace.s8),
        Text(
          l10n.onboarding_later,
          textAlign: TextAlign.center,
          style: context.shiori.caption,
        ),
      ],
    ];
    return OnboardingLayout(
      size: size,
      // Read above the Scaffold, which removes the keyboard inset
      bottomInset: math.max(
        MediaQuery.paddingOf(context).bottom,
        MediaQuery.viewInsetsOf(context).bottom,
      ),
      header: header,
      controls: controls,
      footer: footer,
      typing: MediaQuery.viewInsetsOf(context).bottom > 0,
    );
  }

  Widget _switched(Widget child) => OnboardingStepSwitcher(
    step: _step,
    forward: _forward,
    duration: _motion,
    child: child,
  );

  Widget _stepWords(AppLocalizations l10n) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        _title(l10n),
        textAlign: TextAlign.center,
        style:
            (isTv
                    ? context.shiori.text.screenTitle
                    : context.shiori.text.seriesTitle)
                .copyWith(
                  fontWeight: FontWeight.w600,
                  color: context.shiori.color.fg,
                ),
      ),
      const SizedBox(height: ShioriSpace.s12),
      Text(
        _body(l10n),
        textAlign: TextAlign.center,
        style: (isTv ? context.shiori.text.body : context.shiori.text.row)
            .copyWith(color: context.shiori.color.fgMuted, height: 1.45),
      ),
    ],
  );

  String _title(AppLocalizations l10n) => switch (_step) {
    _Step.language => l10n.onboarding_language_title,
    _Step.libraries => l10n.onboarding_title,
    _Step.repository => l10n.onboarding_repo_title,
  };

  String _body(AppLocalizations l10n) => switch (_step) {
    _Step.language => l10n.onboarding_language_body,
    _Step.libraries => l10n.onboarding_libraries_body,
    _Step.repository => switch (_cameBack ? _sourceless : 0) {
      0 => l10n.onboarding_body,
      final count => l10n.sources_need_repository(count),
    },
  };

  Widget _stepBody(AppLocalizations l10n, double listHeight) => switch (_step) {
    _Step.language => OnboardingLanguageList(maxHeight: listHeight),
    _Step.libraries => OnboardingLibrariesStep(
      libraries: _libraries,
      onLibraryToggled: (type) => setState(() {
        if (!_libraries.remove(type)) {
          _libraries.add(type);
        } else if (_libraries.isEmpty) {
          _libraries.add(type);
        }
      }),
      onRestore: _restore,
      onPair: _pair,
    ),
    _Step.repository => OnboardingRepositoryStep(
      entry: _entry,
      added: _added,
      foldersBefore: _foldersBefore,
      cameBack: _cameBack,
      onOpened: () => setState(() => _opened = true),
      onRestore: _restore,
      onPair: _pair,
    ),
  };
}
