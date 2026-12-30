import 'dart:math' as math;

import 'package:mangayomi/modules/player/widgets/player_lock.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

const double mobilePlayerPortraitControlIconSize = 24;
const double mobilePlayerBottomControlsBottomPadding = 30;

bool usesCompactPortraitPlayerControls({
  required Orientation orientation,
  required double width,
}) => orientation == Orientation.portrait && width < 600;

bool playerBarInOneLine(BuildContext context) =>
    !isDesktop &&
    !isTv &&
    MediaQuery.orientationOf(context) == Orientation.landscape;

double playerBarRoom(BuildContext context) => isTv
    ? MediaQuery.sizeOf(context).height * 0.05 + 128
    : isDesktop
    ? 102
    : playerBarInOneLine(context)
    ? 68
    : 128;

class MobilePlayerTopSafeArea extends StatelessWidget {
  const MobilePlayerTopSafeArea({
    super.key,
    required this.isDesktop,
    required this.child,
  });

  final bool isDesktop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('mobile-player-top-safe-area'),
      padding: EdgeInsets.only(
        top: isDesktop ? 0 : MediaQuery.viewPaddingOf(context).top,
      ),
      child: child,
    );
  }
}

class MobilePlayerTopControlsLayout extends StatelessWidget {
  const MobilePlayerTopControlsLayout({
    super.key,
    required this.compactPortrait,
    required this.backButton,
    required this.title,
    required this.wideActions,
    required this.portraitActions,
  });

  final bool compactPortrait;
  final Widget backButton;
  final Widget title;
  final Widget wideActions;
  final Widget portraitActions;

  @override
  Widget build(BuildContext context) {
    if (!compactPortrait) {
      return Row(
        key: const ValueKey('mobile-player-top-controls-wide'),
        children: [
          backButton,
          Expanded(child: title),
          wideActions,
        ],
      );
    }

    return Row(
      key: const ValueKey('mobile-player-top-controls-portrait'),
      mainAxisSize: MainAxisSize.min,
      children: [
        backButton,
        Expanded(child: title),
        portraitActions,
      ],
    );
  }
}

class MobilePlayerPortraitActionTheme extends StatelessWidget {
  const MobilePlayerPortraitActionTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          iconSize: mobilePlayerPortraitControlIconSize,
          minimumSize: const Size.square(48),
          maximumSize: const Size.square(48),
          padding: EdgeInsets.zero,
        ),
      ),
      child: child,
    );
  }
}

class MobilePlayerControlsOverlayLayout extends StatelessWidget {
  const MobilePlayerControlsOverlayLayout({
    super.key,
    required this.compactPortrait,
    required this.safeInsets,
    required this.topControls,
    required this.primaryControls,
    required this.bottomControls,
    required this.motion,
    required this.locked,
    required this.onLock,
    required this.pictureHeight,
    this.covered = false,
  });

  final bool compactPortrait;
  final EdgeInsets safeInsets;
  final Widget topControls;
  final Widget primaryControls;
  final Widget bottomControls;
  final PlayerLockMotion motion;
  final bool locked;

  final VoidCallback onLock;

  final double pictureHeight;

  final bool covered;

  Widget _leaving(Offset out, Widget child) => IgnorePointer(
    ignoring: locked,
    child: FadeTransition(
      opacity: motion.controls,
      child: SlideTransition(
        position: motion.controls.drive(Tween(begin: out, end: Offset.zero)),
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sides = EdgeInsets.only(
      left: safeInsets.left,
      right: safeInsets.right,
    );
    final upright = MediaQuery.orientationOf(context) == Orientation.portrait;
    Widget padlock(String name, Animation<double> opacity, Offset from) =>
        FadeTransition(
          opacity: opacity,
          child: _Arriving(
            from: motion.locked ? from : Offset.zero,
            child: PlayerLockButton(
              key: ValueKey('player-$name'),
              motion: motion,
              locked: locked,
              onPressed: onLock,
            ),
          ),
        );
    return CustomMultiChildLayout(
      key: ValueKey(
        'mobile-player-controls-overlay-'
        '${compactPortrait ? 'portrait' : 'wide'}',
      ),
      delegate: _ControlsPlaces(
        place: motion.place,
        overPicture: compactPortrait,
        edges: mobilePlayerPadlockEdges(context),
        lowest: upright
            ? MediaQuery.viewPaddingOf(context).bottom +
                  PlayerOffers.roomOf(context)
            : null,
        pictureHeight: pictureHeight,
      ),
      children: [
        if (!motion.locked) ...[
          LayoutId(
            id: _Place.top,
            child: _leaving(
              const Offset(0, -0.25),
              Padding(padding: sides, child: topControls),
            ),
          ),
          LayoutId(
            id: _Place.buttons,
            child: _leaving(Offset.zero, primaryControls),
          ),
          LayoutId(
            id: _Place.bottom,
            child: _leaving(
              const Offset(0, 0.25),
              Padding(
                padding: sides.copyWith(bottom: safeInsets.bottom),
                child: bottomControls,
              ),
            ),
          ),
        ],
        if (!upright && (motion.locked || !locked && !motion.open))
          LayoutId(
            id: _Place.secondLock,
            child: ExcludeSemantics(
              child: padlock(
                'lock-left',
                motion.place,
                const Offset(-ShioriSpace.s16, 0),
              ),
            ),
          ),
        LayoutId(
          id: _Place.lock,
          child: IgnorePointer(
            ignoring: covered || locked && !motion.locked,
            child: AnimatedOpacity(
              opacity: covered ? 0 : 1,
              duration: ShioriMotion.of(context, ShioriMotion.standard),
              child: padlock(
                'lock',
                locked && !motion.locked
                    ? motion.last
                    : kAlwaysCompleteAnimation,
                upright
                    ? const Offset(0, ShioriSpace.s8)
                    : const Offset(ShioriSpace.s16, 0),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Arriving extends StatelessWidget {
  const _Arriving({required this.from, required this.child});

  final Offset from;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(begin: from, end: Offset.zero),
    duration: ShioriMotion.of(context, ShioriMotion.standard),
    curve: ShioriMotion.enterCurve,
    builder: (context, at, child) =>
        Transform.translate(offset: at, child: child),
    child: child,
  );
}

enum _Place { top, buttons, bottom, lock, secondLock }

class _ControlsPlaces extends MultiChildLayoutDelegate {
  _ControlsPlaces({
    required this.place,
    required this.overPicture,
    required this.edges,
    required this.lowest,
    required this.pictureHeight,
  }) : super(relayout: place);

  final Animation<double> place;

  final bool overPicture;
  final EdgeInsets edges;

  final double? lowest;
  final double pictureHeight;

  @override
  void performLayout(Size size) {
    final Size(:width, :height) = size;
    double row(_Place place) => hasChild(place)
        ? layoutChild(place, BoxConstraints.tightFor(width: width)).height
        : 0;
    final top = row(_Place.top), bottom = row(_Place.bottom);
    if (hasChild(_Place.top)) positionChild(_Place.top, Offset.zero);
    if (hasChild(_Place.bottom)) {
      positionChild(_Place.bottom, Offset(0, height - bottom));
    }
    final between = overPicture
        ? Offset.zero & size
        : Rect.fromLTRB(0, top, width, math.max(top, height - bottom));
    if (hasChild(_Place.buttons)) {
      layoutChild(_Place.buttons, BoxConstraints.tight(between.size));
      positionChild(_Place.buttons, between.topLeft);
    }

    final lock = layoutChild(_Place.lock, const BoxConstraints());
    if (lowest case final lowest?) {
      final foot = (height + pictureHeight) / 2;
      final free = height - lowest - ShioriSpace.s8 - lock.height;
      final aside = foot + ShioriSpace.s8;
      final least = free + PlayerOffers._offers;
      positionChild(
        _Place.lock,
        foot > free && aside <= least
            ? Offset(edges.left, aside)
            : Offset(
                (width - lock.width) / 2,
                math.min(foot + ShioriSpace.s24, free),
              ),
      );
      return;
    }
    final middle = (height - lock.height) / 2;
    final beside = between.center.dy - lock.height / 2;
    positionChild(
      _Place.lock,
      Offset(
        width - edges.right - lock.width,
        beside + (middle - beside) * place.value,
      ),
    );
    if (!hasChild(_Place.secondLock)) return;
    layoutChild(_Place.secondLock, const BoxConstraints());
    positionChild(_Place.secondLock, Offset(edges.left, middle));
  }

  @override
  bool shouldRelayout(_ControlsPlaces old) =>
      old.place != place ||
      old.overPicture != overPicture ||
      old.edges != edges ||
      old.lowest != lowest ||
      old.pictureHeight != pictureHeight;
}

EdgeInsets mobilePlayerControlInsets(BuildContext context) =>
    EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom);

EdgeInsets mobilePlayerPadlockEdges(BuildContext context) {
  final padding = MediaQuery.paddingOf(context);
  return EdgeInsets.only(
    left: math.max(padding.left, ShioriSpace.s16),
    right: math.max(padding.right, ShioriSpace.s16),
  );
}

EdgeInsets mobilePlayerPadlockClearance(BuildContext context) =>
    mobilePlayerPadlockEdges(context) +
    const EdgeInsets.symmetric(
      horizontal: PlayerLockButton.side + ShioriSpace.s12,
    );

class PlayerOffers extends StatelessWidget {
  const PlayerOffers({
    super.key,
    required this.besidePadlock,
    required this.skip,
    this.upNext,
    this.atTop = false,
  });

  final bool atTop;

  final bool besidePadlock;
  final Widget skip;
  final Widget? upNext;

  static const double _offers = ShioriSpace.s48 + ShioriSpace.s32;

  static double roomOf(BuildContext context) =>
      playerBarRoom(context) + _offers;

  static Widget _whole(Widget offer) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerRight,
    child: offer,
  );

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewPaddingOf(context);
    final clearance =
        besidePadlock &&
            !atTop &&
            MediaQuery.orientationOf(context) == Orientation.landscape
        ? mobilePlayerPadlockClearance(context)
        : null;
    final top = atTop ? insets.top + kToolbarHeight : null;
    final bottom = atTop ? null : insets.bottom + playerBarRoom(context);
    return Stack(
      children: [
        if (clearance != null)
          Positioned(
            right: clearance.right - ShioriSpace.s32,
            bottom: bottom! - ShioriSpace.s16,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ?upNext,
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: ShioriSpace.s32),
                  child: skip,
                ),
              ],
            ),
          )
        else
          Positioned(
            left:
                insets.left +
                (atTop ? ShioriSpace.s8 : ShioriSpace.s48 + ShioriSpace.s12),
            right: insets.right + ShioriSpace.s8,
            top: top,
            bottom: bottom,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              verticalDirection: atTop
                  ? VerticalDirection.down
                  : VerticalDirection.up,
              spacing: ShioriSpace.s4,
              children: [
                _whole(skip),
                if (upNext case final upNext?)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: ShioriSpace.s8,
                    ),
                    child: _whole(upNext),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

int? titleSeconds(String title) => int.tryParse(
  RegExp(r'^\+?\s*(\d{1,3})\s*s?$').firstMatch(title.trim())?.group(1) ?? '',
);
