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
import 'package:mangayomi/modules/onboarding/widgets/onboarding_steps.dart';
import 'package:mangayomi/modules/settings/sync/device_sync/join_host.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:mangayomi/services/local_books/local_titles.dart';
import 'package:mangayomi/services/sourceless_titles.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/item_type_filters.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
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

enum _Step { language, libraries, repository }

class _OnboardingScreenState extends ConsumerState<_OnboardingBody>
    with WidgetsBindingObserver {
  final _controller = TextEditingController();

  final _words = GlobalKey();
  final _controls = GlobalKey();

  _Step _step = _firstStep;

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

  bool _adding = false;
  String? _error;
  Repo? _added;

  final Set<ItemType> _addedKinds = {};

  bool _hasAddedLocalFolder = false;

  bool _cameBack = false;

  @override
  void initState() {
    super.initState();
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
    _controller.dispose();
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    if (await Navigator.of(context).maybePop()) return true;
    if (!_adding && _step != _firstStep) _back();
    return true;
  }

  /// Implicit animations assert on a zero duration
  Duration get _motion => ShioriMotion.reducedOf(context)
      ? const Duration(milliseconds: 1)
      : const Duration(milliseconds: 260);

  bool get _urlLooksValid {
    final text = _controller.text.trim();
    return text.isNotEmpty && Uri.tryParse(text)?.isAbsolute == true;
  }

  List<_Step> get _visibleSteps => [
    _Step.language,
    if (!isTv) _Step.libraries,
    _Step.repository,
  ];

  static const _Step _firstStep = _Step.language;

  void _goTo(_Step step, {bool forward = true}) {
    // Unfocus, or the fading step keeps the TV remote's focus
    if (isTv) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _forward = forward;
      _step = step;
    });
  }

  void _next() {
    if (_step == _Step.language) {
      return _goTo(isTv ? _Step.repository : _Step.libraries);
    }
    _applyLibraries();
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
    _hasAnyRepo ? _leave() : _goTo(_Step.repository);
  }

  bool get _hasAnyRepo => ItemType.values.any(
    (type) => ref.read(extensionsRepoStateProvider(type)).isNotEmpty,
  );

  void _back() {
    final steps = _visibleSteps;
    final index = steps.indexOf(_step);
    if (index <= 0) return;
    _goTo(steps[index - 1], forward: false);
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

  Future<void> _addRepo() async {
    final l10n = l10nLocalizations(context)!;
    final url = _controller.text.trim();
    setState(() {
      _adding = true;
      _error = null;
    });
    try {
      final info = await ref.read(getRepoInfosProvider(jsonUrl: url).future);
      if (info == null) {
        setState(() => _error = l10n.onboarding_repo_failed);
        return;
      }
      await addRepository(ref, info);
      if (!mounted) return;
      setState(() {
        _added = info.repo;
        if (info.runsHere) _addedKinds.addAll(info.kinds);
        _controller.clear();
      });
      if (!info.runsHere) botToast(l10n.mihon_not_on_ios);
    } catch (e, stack) {
      recordError(e, stack: stack, source: 'onboarding repository');
      setState(() => _error = l10n.onboarding_repo_failed);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _finish() async {
    if (_cameBack && _added != null) {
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
    for (final type in ItemType.values) {
      ref.listen(extensionsRepoStateProvider(type), (before, repos) {
        if (repos.length <= (before?.length ?? 0)) return;
        setState(() {
          _added = repos.last;
          _addedKinds.add(type);
        });
      });
    }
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
            if (_step != _firstStep)
              Align(
                alignment: AlignmentDirectional.topStart,
                child: Padding(
                  padding: EdgeInsets.all(isTv ? 12 : 4)
                      .add(tvOverscanHorizontalInsets(context)),
                  child: IconButton(
                    onPressed: _adding ? null : _back,
                    tooltip: l10n.go_back,
                    icon: const BackButtonIcon(),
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
            : 80,
        color: theme.brightness == Brightness.light
            ? Colors.black
            : Colors.white,
        fit: BoxFit.contain,
      ),
      const SizedBox(height: ShioriSpace.s16),
      OnboardingStepDots(
        steps: _visibleSteps.length,
        current: _visibleSteps.indexOf(_step),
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
      if (_step == _Step.repository && (_added != null || _hasAddedLocalFolder))
        ShioriButton(
          expand: true,
          onPressed: _adding ? null : _finish,
          label: _leaveLabel(l10n),
        )
      else
        ShioriButton.quiet(
          onPressed: _adding ? null : _finish,
          label: _leaveLabel(l10n),
        ),
      if (isTv && _step == _Step.repository && _added == null) ...[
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
    _Step.repository => l10n.onboarding_body,
  };

  String _leaveLabel(AppLocalizations l10n) =>
      _step == _Step.repository && (_added != null || _hasAddedLocalFolder)
      ? l10n.go_on
      : l10n.onboarding_skip;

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
      controller: _controller,
      isAdding: _adding,
      error: _error,
      added: _added,
      urlLooksValid: _urlLooksValid,
      onChanged: (_) => setState(() => _error = null),
      onSubmitted: (_) => _urlLooksValid && !_adding ? _addRepo() : null,
      onAddRepo: _addRepo,
      onFolderChanged: (hasFolder) =>
          setState(() => _hasAddedLocalFolder = hasFolder),
      onRestore: _restore,
      onPair: _pair,
    ),
  };
}
