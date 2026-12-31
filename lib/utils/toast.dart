import 'dart:async';
import 'dart:math' as math;

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:go_router/go_router.dart';
import 'package:collection/collection.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/services/after_undo.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/measured.dart';
import 'package:mangayomi/utils/once_built.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/tv_keys.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Drops messages without a host on screen, BotToast would throw
class MessageHost extends StatefulWidget {
  const MessageHost({super.key, required this.child});

  static Widget over(BuildContext context, Widget? child) =>
      MessageHost(child: child!);

  final Widget child;

  static var _hosts = 0;

  @override
  State<MessageHost> createState() => _MessageHostState();
}

class _MessageHostState extends State<MessageHost> {
  final _host = BotToastInit();

  @override
  void initState() {
    super.initState();
    MessageHost._hosts++;
  }

  @override
  void dispose() {
    MessageHost._hosts--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _host(context, widget.child);
}

final tabBarFoot = ValueNotifier<double?>(null);

typedef _Standing = ({ValueListenable<ShioriToastLine> line, bool everywhere});
final _lines = ValueNotifier<List<_Standing>>(const []);

final _standing = ValueNotifier(0.0);
void Function()? _closeBar;

final _small = ValueNotifier<Map<Object, ({double height, bool lowest})>>(
  const {},
);

class MessagesAbove extends StatefulWidget {
  const MessagesAbove({
    super.key,
    this.lowest = true,
    this.shown = true,
    this.gap = 0,
    required this.child,
  });

  final bool lowest;

  final bool shown;

  final double gap;
  final Widget child;

  @override
  State<MessagesAbove> createState() => _MessagesAboveState();
}

class _MessagesAboveState extends State<MessagesAbove> {
  double _height = 0;
  bool _shown = false;

  void _tell() => onceBuilt(() {
    final now = mounted && _shown && widget.shown && _height > 0
        ? (height: _height + widget.gap, lowest: widget.lowest)
        : null;
    if (_small.value[this] == now) return;
    _small.value = {
      for (final MapEntry(:key, :value) in _small.value.entries)
        if (key != this) key: value,
      this: ?now,
    };
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _tell();
  }

  @override
  void didUpdateWidget(MessagesAbove oldWidget) {
    super.didUpdateWidget(oldWidget);
    _tell();
  }

  @override
  void dispose() {
    _tell();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Measured(
    onSize: (size) {
      _height = size.height;
      _tell();
    },
    child: widget.child,
  );
}

final _passing = ValueNotifier<Set<Object>>(const {});

class _Passes extends StatefulWidget {
  const _Passes({required this.coming, required this.child});

  final Animation<double> coming;
  final Widget child;

  @override
  State<_Passes> createState() => _PassesState();
}

class _PassesState extends State<_Passes> {
  void _tell(bool here) => onceBuilt(
    () => _passing.value = {
      for (final other in _passing.value)
        if (other != this) other,
      if (here) this,
    },
  );

  void _look(AnimationStatus status) {
    if (status == AnimationStatus.reverse) _tell(false);
  }

  @override
  void initState() {
    super.initState();
    widget.coming.addStatusListener(_look);
    _tell(true);
  }

  @override
  void dispose() {
    widget.coming.removeStatusListener(_look);
    _tell(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _MakesWay extends StatefulWidget {
  const _MakesWay({required this.child});

  final Widget child;

  @override
  State<_MakesWay> createState() => _MakesWayState();
}

class _MakesWayState extends State<_MakesWay>
    with SingleTickerProviderStateMixin {
  late final _there = AnimationController(
    vsync: this,
    duration: ShioriMotion.standard,
    value: _passing.value.isEmpty ? 1 : 0,
  );

  void _look() => _passing.value.isEmpty ? _there.forward() : _there.reverse();

  @override
  void initState() {
    super.initState();
    _passing.addListener(_look);
  }

  @override
  void dispose() {
    _passing.removeListener(_look);
    _there.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ShioriToastFade(shown: _there, child: widget.child);
}

void Function() botToast(
  String title, {
  String? detail,
  int second = 10,
  double alignX = 0,
  double alignY = 0.99,
  int animationDuration = 200,
  List<DismissDirection> dismissDirections = _swipes,
  bool onlyOne = true,
  bool showIcon = true,
  int maxLines = 6,
  VoidCallback? onDetails,
  String? detailsLabel,
  ShioriToastTone? tone,
  List<ShioriToastAction> actions = const [],
  VoidCallback? onClosed,
}) {
  if (MessageHost._hosts == 0) return () {};
  final spoken = WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .accessibleNavigation;
  final takesFocus = isTv && tvOkJustPressed;
  Widget card(void Function() cancel, {required bool closes}) =>
      ShioriToastCard(
        message: title,
        detail: detail,
        maxLines: maxLines,
        showIcon: showIcon,
        tone: tone ?? ShioriToastTone.info,
        takesFocus: takesFocus,
        actions: [
          if (onDetails != null)
            ShioriToastAction(
              detailsLabel ?? localizedMessage((l10n) => l10n.details),
              () {
                cancel();
                onDetails();
              },
            ),
          for (final action in actions)
            ShioriToastAction(action.label, () {
              cancel();
              action.onPressed();
            }, semanticLabel: action.semanticLabel),
          if (closes)
            ShioriToastAction(localizedMessage((l10n) => l10n.close), cancel),
        ],
      );
  final kept = (actions.isNotEmpty || onDetails != null) && spoken;
  if (kept) keptMessages.value++;
  return _show(
    alignX: alignX,
    alignY: alignY,
    onlyOne: onlyOne,
    dismissDirections: dismissDirections,
    duration: kept ? null : Duration(seconds: second),
    passes: !kept && second <= 10,
    // Deferred, notifiers can't change during dispose
    onClose: () => scheduleMicrotask(() {
      if (kept) keptMessages.value--;
      onClosed?.call();
    }),
    animation: Duration(milliseconds: animationDuration),
    card: (cancel) => card(cancel, closes: kept),
  );
}

void Function() standingLine(
  ValueListenable<ShioriToastLine> line, {
  bool everywhere = false,
}) {
  if (MessageHost._hosts == 0) return () {};
  final standing = (line: line, everywhere: everywhere);
  _lines.value = [..._lines.value, standing];
  _closeBar ??= _showBar();
  return () {
    if (!_lines.value.contains(standing)) return;
    _lines.value = [
      for (final other in _lines.value)
        if (other != standing) other,
    ];
    if (_lines.value.isNotEmpty) return;
    _standing.value = 0;
    _closeBar?.call();
    _closeBar = null;
  };
}

void Function() _showBar() {
  final dismiss = _show(
    dismissDirections: const [DismissDirection.none],
    isBar: true,
    card: (_) => const _StandingBar(),
  );
  BotToast.cacheCancelFunc[BotToast.notificationKey]?.remove(dismiss);
  return dismiss;
}

class _StandingBar extends StatefulWidget {
  const _StandingBar();

  @override
  State<_StandingBar> createState() => _StandingBarState();
}

class _StandingBarState extends State<_StandingBar> {
  Widget _shown = const SizedBox();

  @override
  void dispose() {
    final gone = _lines.value;
    if (gone.isNotEmpty) {
      _closeBar = null;
      scheduleMicrotask(() {
        _standing.value = 0;
        _lines.value = [
          for (final line in _lines.value)
            if (!gone.contains(line)) line,
        ];
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Measured(
    onSize: (size) {
      if (_lines.value.isNotEmpty) _standing.value = size.height;
    },
    child: _MakesWay(
      child: _ByPage(
        (_, page) => ValueListenableBuilder(
          valueListenable: _lines,
          builder: (_, lines, _) {
            if (lines.isEmpty) return _shown;
            final reads = _reading.contains(page);
            final here = [
              for (final (:line, :everywhere) in lines)
                if (everywhere || !reads) line,
            ];
            return _shown = here.isEmpty
                ? const SizedBox()
                : ListenableBuilder(
                    listenable: Listenable.merge(here),
                    builder: (_, _) => ShioriStandingToast(
                      lines: [for (final line in here) line.value]
                          .sortedBy<num>((line) => line.runs ? 0 : 1),
                    ),
                  );
          },
        ),
      ),
    ),
  );
}

const _swipes = [DismissDirection.horizontal, DismissDirection.down];

const _beside = 20.0;

void Function() _show({
  required Widget Function(void Function() cancel) card,
  required List<DismissDirection> dismissDirections,
  double alignX = 0,
  double alignY = 0.99,
  bool onlyOne = true,
  bool passes = false,
  bool isBar = false,
  Duration? duration,
  VoidCallback? onClose,
  Duration animation = const Duration(milliseconds: 200),
}) {
  final atFoot = alignY > 0;
  return BotToast.showCustomNotification(
    onlyOne: onlyOne,
    dismissDirections: dismissDirections,
    align: Alignment(alignX, alignY),
    duration: duration,
    onClose: onClose,
    animationDuration: animation,
    animationReverseDuration: animation,
    wrapToastAnimation: (controller, _, child) {
      final shown = controller.drive(
        CurveTween(curve: ShioriMotion.standardCurve),
      );
      final message = ShioriToastFade(
        shown: shown,
        child: SlideTransition(
          position: shown.drive(
            Tween(begin: Offset(0, alignY.sign / 2), end: Offset.zero),
          ),
          child: child,
        ),
      );
      return passes && atFoot
          ? _Passes(coming: controller, child: message)
          : message;
    },
    wrapAnimation: (_, _, child) => ListenableBuilder(
      listenable: Listenable.merge([_standing, _small, tabBarFoot]),
      builder: (context, _) {
        final standing = _standing.value;
        final media = MediaQuery.of(context);
        final tabs =
            tabBarFoot.value ??
            (wantsNavRail(media.size) ? 0.0 : media.padding.bottom + 80);
        final foot = media.viewInsets.bottom > 0
            ? 0.0
            : switch (_small.value.values.lastOrNull) {
                null => tabs,
                (:final height, lowest: true) => math.max(tabs, height),
                (:final height, lowest: false) => tabs + height,
              };
        double off(double free) => math.max(0, _beside - free);
        final clear = foot > 0
            ? math.max(0.0, foot + ShioriSpace.s8 - media.padding.bottom)
            : off(media.padding.bottom);
        return AnimatedPadding(
          duration: ShioriMotion.of(context, ShioriMotion.standard),
          curve: ShioriMotion.standardCurve,
          padding: !atFoot
              ? EdgeInsets.only(top: off(media.padding.top))
              : EdgeInsets.only(
                  bottom: isBar || passes || standing == 0
                      ? clear
                      : clear + standing + ShioriSpace.s8,
                ),
          child: _Legible(child: child),
        );
      },
    ),
    toastBuilder: (cancel) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: _beside),
      child: card(cancel),
    ),
  );
}

class _ByPage extends StatelessWidget {
  const _ByPage(this.builder);

  final Widget Function(BuildContext context, String? page) builder;

  @override
  Widget build(BuildContext context) {
    final page = navigatorKey.currentContext;
    final router = page == null ? null : GoRouter.maybeOf(page);
    if (router == null) return builder(context, null);
    final pages = router.routerDelegate;
    return ListenableBuilder(
      listenable: pages,
      builder: (context, _) => builder(
        context,
        pages.currentConfiguration.lastOrNull?.matchedLocation,
      ),
    );
  }
}

const _reading = {'/mangaReaderView', '/novelReaderView', '/animePlayerView'};

/// Only iOS blurs a web view from above, elsewhere its text shows through
class _Legible extends StatelessWidget {
  const _Legible({required this.child});

  final Widget child;

  static const _pages = {'/novelReaderView', '/mangawebview'};

  @override
  Widget build(BuildContext context) => _ByPage(
    (context, page) => ShioriGlassScope(
      clear: (isIOS || !_pages.contains(page)) && ShioriGlassScope.of(context),
      child: child,
    ),
  );
}

void Function() toastWithUndo(
  String message, {
  required VoidCallback act,
  required VoidCallback undo,
}) {
  void Function() close = () {};
  final stop = afterUndo(() {
    close();
    act();
  });
  close = botToast(
    message,
    tone: ShioriToastTone.success,
    actions: [
      ShioriToastAction(localizedMessage((l10n) => l10n.undo), () {
        stop();
        undo();
      }),
    ],
  );
  return () {
    stop();
    close();
  };
}
