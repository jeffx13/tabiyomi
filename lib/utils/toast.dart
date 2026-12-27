import 'dart:async';
import 'dart:math' as math;

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:go_router/go_router.dart';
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
    if (--MessageHost._hosts == 0) _standing.value = const {};
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _host(context, widget.child);
}

final tabBarFoot = ValueNotifier<double?>(null);

final _standing = ValueNotifier<Map<Object, double>>(const {});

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
  ValueListenable<(String, double?)>? progress,
  bool stays = false,
}) {
  if (MessageHost._hosts == 0) return () {};
  if (progress != null) {
    return standingCard(
      (close) => ValueListenableBuilder(
        valueListenable: progress,
        builder: (_, at, _) => ShioriProgressToast(
          title: title,
          message: at.$1,
          value: at.$2,
          stop: ShioriToastAction(actions.single.label, () {
            close();
            actions.single.onPressed();
          }),
        ),
      ),
    );
  }
  final spoken = WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .accessibleNavigation;
  final takesFocus = isTv && tvOkJustPressed;
  Widget card(void Function() cancel, {required bool closes}) =>
      ShioriToastCard(
        message: title,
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
  if (stays) {
    return standingCard(
      (close) => card(close, closes: spoken || isTv),
      swipes: true,
    );
  }
  final kept = (actions.isNotEmpty || onDetails != null) && spoken;
  if (kept) keptMessages.value++;
  return _show(
    alignX: alignX,
    alignY: alignY,
    onlyOne: onlyOne,
    dismissDirections: dismissDirections,
    duration: kept ? null : Duration(seconds: second),
    passes: !kept && second <= 10,
    onClose: kept ? () => scheduleMicrotask(() => keptMessages.value--) : null,
    animation: Duration(milliseconds: animationDuration),
    card: (cancel) => card(cancel, closes: kept),
  );
}

void Function() standingCard(
  Widget Function(void Function() close) card, {
  bool swipes = false,
}) {
  if (MessageHost._hosts == 0) return () {};
  final who = Object();
  void leave() => _standing.value = {..._standing.value}..remove(who);
  late final void Function() close;
  final dismiss = _show(
    dismissDirections: swipes ? _swipes : const [DismissDirection.none],
    onClose: swipes ? () => scheduleMicrotask(leave) : null,
    card: (_) => Measured(
      onSize: (size) {
        final told = _standing.value[who];
        if (told == null || told == size.height) return;
        _standing.value = {..._standing.value, who: size.height};
      },
      child: _MakesWay(child: _OffReading(child: card(() => close()))),
    ),
  );
  BotToast.cacheCancelFunc[BotToast.notificationKey]?.remove(dismiss);
  _standing.value = {..._standing.value, who: 0};
  return close = () {
    leave();
    dismiss();
  };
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
  Duration? duration,
  VoidCallback? onClose,
  Duration animation = const Duration(milliseconds: 200),
}) {
  final atFoot = alignY > 0;
  final under = atFoot && !passes
      ? [..._standing.value.keys]
      : const <Object>[];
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
                  bottom: [
                    for (final who in under)
                      if (standing[who] case final height? when height > 0)
                        height + ShioriSpace.s8,
                  ].fold(clear, (sum, height) => sum + height),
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

class _OffReading extends StatelessWidget {
  const _OffReading({required this.child});

  final Widget child;

  static const _pages = {
    '/mangaReaderView',
    '/novelReaderView',
    '/animePlayerView',
  };

  @override
  Widget build(BuildContext context) => _ByPage(
    (_, page) => Offstage(offstage: _pages.contains(page), child: child),
  );
}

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
