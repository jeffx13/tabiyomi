import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/modules/widgets/bottom_text_widget.dart';
import 'package:mangayomi/modules/widgets/text_lines_height.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/tv_keys.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/retry_when_online.dart';
import 'package:mangayomi/utils/connectivity.dart';

class CoverViewWidget extends StatefulWidget {
  final List<Widget> children;
  final bool? isLongPressed;
  final ImageProvider? image;
  final bool isComfortableGrid;
  final Widget? bottomTextWidget;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  // Without autofocus the d-pad never reaches the TV grid
  final bool autofocus;
  final ValueChanged<bool>? onFocusChange;
  final double progress;

  final Widget Function(Widget cover)? fly;

  final String? label;

  final bool tight;

  final Widget? picture;
  const CoverViewWidget({
    super.key,
    required this.children,
    this.isComfortableGrid = false,
    this.bottomTextWidget,
    required this.onTap,
    this.image,
    this.onLongPress,
    this.isLongPressed,
    this.onSecondaryTap,
    this.autofocus = false,
    this.onFocusChange,
    this.progress = 0,
    this.fly,
    this.label,
    this.tight = false,
    this.picture,
  });

  @override
  State<CoverViewWidget> createState() => _CoverViewWidgetState();
}

class _CoverViewWidgetState extends State<CoverViewWidget> {
  bool _held = false;
  bool _pressed = false;

  bool _focused = false;

  VoidCallback? _callOff;
  int _again = 0;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onHighlightModeChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _fetch();
  }

  @override
  void didUpdateWidget(CoverViewWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image) {
      _callOff?.call();
      _fetch();
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightModeChanged);
    _callOff?.call();
    super.dispose();
  }

  /// Ink loads its image only when painted, covers show empty
  void _fetch() {
    final image = widget.image;
    if (image == null || !TickerMode.valuesOf(context).enabled) return;
    unawaited(
      precacheImage(
        image,
        context,
        onError: (_, _) {
          if (!mounted || widget.image != image) return;
          _callOff?.call();
          _callOff = retryWhenOnline(() => unawaited(_askAgain(image)));
        },
      ),
    );
  }

  Future<void> _askAgain(ImageProvider image) async {
    await askImageAgain(image);
    if (!mounted) return;
    setState(() => _again++);
    _fetch();
  }

  void _onHighlightModeChanged(FocusHighlightMode mode) {
    if (!isTv && mode != FocusHighlightMode.traditional && _focused) {
      setState(() => _focused = false);
    }
  }

  void _onFocusChange(bool hasFocus) {
    widget.onFocusChange?.call(hasFocus);
    final show =
        hasFocus &&
        (isTv ||
            FocusManager.instance.highlightMode ==
                FocusHighlightMode.traditional);
    if (mounted && show != _focused) {
      setState(() => _focused = show);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showOverlay = widget.isLongPressed != null && widget.isLongPressed!;
    final showBottomText =
        widget.isComfortableGrid && widget.bottomTextWidget != null;
    final pop = _focused ? 1.06 : 1.0;
    // InkWell keys only tap, so a remote could not long-press
    final tokens = context.shiori;
    final c = tokens.color;
    final motion = ShioriMotion.of(context, ShioriMotion.fast);
    final veil = showOverlay
        ? Positioned.fill(
            child: ColoredBox(
              color: c.accent.withValues(alpha: Alphas.secondary),
            ),
          )
        : null;
    final check = showOverlay
        ? Positioned.fill(
            child: Center(
              child: Icon(
                Symbols.check_circle_rounded,
                fill: 1,
                color: c.onAccent,
                size: tokens.scaled(32),
              ),
            ),
          )
        : null;
    final ring = BoxDecoration(
      borderRadius: BorderRadius.circular(ShioriShape.cover + 3),
      border: Border.all(
        color: _focused ? c.accent : Colors.transparent,
        width: 3,
        strokeAlign: widget.tight
            ? BorderSide.strokeAlignOutside
            : BorderSide.strokeAlignInside,
      ),
    );
    final picture = widget.picture;
    Widget ink(Widget? child, {Color? focusColor}) => InkWell(
      autofocus: widget.autofocus,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onSecondaryTap: widget.onSecondaryTap,
      onFocusChange: _onFocusChange,
      focusColor: focusColor,
      child: child,
    );
    final cover = AnimatedContainer(
      duration: motion,
      curve: ShioriMotion.standardCurve,
      transform: Matrix4.identity()..scaleByDouble(pop, pop, pop, 1),
      transformAlignment: Alignment.center,
      decoration: widget.tight ? null : ring,
      foregroundDecoration: widget.tight ? ring : null,
      child: (widget.fly ?? (cover) => cover)(
        Material(
          borderRadius: BorderRadius.circular(ShioriShape.cover),
          color: widget.image == null && picture == null
              ? Colors.transparent
              : c.ink2,
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            label: widget.label,
            selected: widget.isLongPressed,
            child: picture != null
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      picture,
                      Material(
                        type: MaterialType.transparency,
                        child: ink(null, focusColor: Colors.transparent),
                      ),
                    ],
                  )
                : ink(
                    widget.image == null
                        ? Stack(
                            children: [
                              ?veil,
                              widget.isComfortableGrid
                                  ? Column(children: widget.children)
                                  : Stack(children: widget.children),
                              ?check,
                            ],
                          )
                        : Ink.image(
                            key: ValueKey(_again),
                            fit: BoxFit.cover,
                            image: widget.image!,
                            child: Stack(
                              children: [
                                ?veil,
                                ...widget.children,
                                if (widget.progress > 0)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: CoverProgressLine(
                                      value: widget.progress,
                                      color: c.accent,
                                    ),
                                  ),
                                ?check,
                              ],
                            ),
                          ),
                  ),
          ),
        ),
      ),
    );
    Widget card = Padding(
      padding: widget.tight
          ? EdgeInsets.zero
          : const EdgeInsets.all(ShioriSpace.s4),
      child: Column(
        mainAxisSize: picture == null ? MainAxisSize.max : MainAxisSize.min,
        children: [
          picture == null
              ? Expanded(child: cover)
              : AspectRatio(aspectRatio: coverAspect, child: cover),
          if (showBottomText) const SizedBox(height: ShioriSpace.s4),
          if (showBottomText)
            ExcludeSemantics(
              excluding: widget.label != null,
              child: InkWell(
                canRequestFocus: false,
                borderRadius: BorderRadius.circular(ShioriShape.cover),
                onTap: widget.onTap,
                onLongPress: widget.onLongPress,
                onSecondaryTap: widget.onSecondaryTap,
                child: widget.bottomTextWidget,
              ),
            ),
        ],
      ),
    );
    final longPress = widget.onLongPress;
    if (isTv && longPress != null) {
      card = Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, event) {
          if (!tvIsSelectKey(event.logicalKey)) return KeyEventResult.ignored;
          if (event is KeyDownEvent) {
            _held = false;
            _pressed = true;
            return KeyEventResult.handled;
          }
          if (event is KeyRepeatEvent) {
            if (_pressed) _held = true;
            return KeyEventResult.handled;
          }
          if (event is KeyUpEvent) {
            if (!_pressed) return KeyEventResult.ignored;
            if (_held) {
              longPress();
            } else {
              widget.onTap();
            }
            _held = false;
            _pressed = false;
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: card,
      );
    }
    return card;
  }
}

class CoverPicture extends StatefulWidget {
  const CoverPicture({super.key, required this.image});

  final ImageProvider? image;

  @override
  State<CoverPicture> createState() => _CoverPictureState();
}

class _CoverPictureState extends State<CoverPicture> {
  int _again = 0;

  Future<void> _askAgain(ImageProvider image) async {
    await askImageAgain(image);
    if (mounted) setState(() => _again++);
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.image;
    return ExcludeSemantics(
      child: image == null
          ? const MissingCover()
          : Image(
              key: ValueKey(_again),
              image: image,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              frameBuilder: (context, child, frame, sync) =>
                  sync || frame != null ? child : const ShioriSkeleton.cover(),
              errorBuilder: (_, _, _) => RetryWhenOnline(
                onRetry: () => unawaited(_askAgain(image)),
                child: const MissingCover(),
              ),
            ),
    );
  }
}

class CoverTile extends StatelessWidget {
  const CoverTile({
    super.key,
    required this.width,
    required this.image,
    required this.title,
    required this.onTap,
    this.onLongPress,
    this.subtitle,
    this.over,
    this.autofocus = false,
  });

  final double width;
  final ImageProvider? image;
  final String title;
  final String? subtitle;

  final Widget? over;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;

  static double wordsHeight(BuildContext context) {
    final meta = context.shiori.text.meta;
    return ShioriSpace.s4 +
        textLinesHeight(context, BottomTextWidget.nameStyle(context), 2) +
        math.max(
          textLinesHeight(context, meta, 1),
          textLinesHeight(context, meta, 1, line: '★ 8.8'),
        );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final cover = CoverPicture(image: image);
    return SizedBox(
      width: width,
      child: Semantics(
        button: true,
        child: CoverViewWidget(
          picture: over == null
              ? cover
              : Stack(fit: StackFit.expand, children: [cover, over!]),
          tight: true,
          isComfortableGrid: true,
          label: title,
          autofocus: autofocus,
          onTap: onTap,
          onLongPress: onLongPress,
          bottomTextWidget: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WholeText.name(
                  title,
                  width: width,
                  maxLines: 2,
                  style: BottomTextWidget.nameStyle(context),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.text.meta.copyWith(
                      color: tokens.color.fgMuted,
                    ),
                  ),
              ],
            ),
          ),
          children: const [],
        ),
      ),
    );
  }
}

class CoverProgressLine extends StatelessWidget {
  const CoverProgressLine({
    super.key,
    required this.value,
    required this.color,
  });

  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 3,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: ShioriScrim.onImage),
          FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: value.clamp(0.0, 1.0),
            child: ColoredBox(color: color),
          ),
        ],
      ),
    );
  }
}
