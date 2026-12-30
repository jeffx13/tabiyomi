import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/player/widgets/mobile_player_controls_layout.dart';
import 'package:mangayomi/modules/player/widgets/subtitle_view.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class RaisedSubtitles extends ConsumerStatefulWidget {
  const RaisedSubtitles({
    super.key,
    required this.controller,
    required this.raised,
    required this.drawn,
    required this.fit,
  });

  final VideoController controller;
  final bool raised;

  final bool drawn;

  final ValueListenable<BoxFit> fit;

  @override
  ConsumerState<RaisedSubtitles> createState() => _RaisedSubtitlesState();
}

class _RaisedSubtitlesState extends ConsumerState<RaisedSubtitles> {
  double get _lift =>
      MediaQuery.viewPaddingOf(context).bottom + playerBarRoom(context);

  List<StreamSubscription<int?>> _sizes = const [];

  late final AppLifecycleListener _app;

  @override
  void initState() {
    super.initState();
    _app = AppLifecycleListener(onHide: () => _raise(0), onShow: _moveRaised);
    widget.fit.addListener(_moveRaised);
    final player = widget.controller.player;
    if (player.platform is! NativePlayer) return;
    _sizes = [
      for (final side in [player.stream.width, player.stream.height])
        side.listen((_) => _moveRaised()),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.sizeOf(context);
    MediaQuery.viewPaddingOf(context);
    _moveRaised();
  }

  @override
  void didUpdateWidget(RaisedSubtitles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fit != oldWidget.fit) {
      oldWidget.fit.removeListener(_moveRaised);
      widget.fit.addListener(_moveRaised);
    }
    if (widget.raised != oldWidget.raised) _moveMpvSubtitles();
  }

  @override
  void dispose() {
    _app.dispose();
    widget.fit.removeListener(_moveRaised);
    for (final side in _sizes) {
      side.cancel();
    }
    super.dispose();
  }

  void _moveRaised() {
    if (!widget.raised) return;
    _moveMpvSubtitles();
    // A new size doesn't schedule a frame
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _moveMpvSubtitles() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final screen = context.size ?? Size.zero;
      if (screen.isEmpty) return;
      final PlayerState(:width, :height) = widget.controller.player.state;
      final video = Size(
        (width ?? 1920).toDouble(),
        (height ?? 1080).toDouble(),
      );
      final FittedSizes(:source, :destination) = applyBoxFit(
        widget.fit.value,
        video,
        screen,
      );
      final picture = video.height * destination.height / source.height;
      final covered = (picture - screen.height) / 2 + _lift;
      _raise(widget.raised ? max(0.0, covered) / picture * 100 : 0.0);
    });
  }

  void _raise(double lift) {
    final player = widget.controller.player.platform;
    if (player is! NativePlayer) return;
    unawaited(
      player.setProperty('sub-pos', '${(100 - lift).clamp(0, 100).round()}'),
    );
  }

  @override
  Widget build(BuildContext context) =>
      !widget.drawn || ref.read(useLibassStateProvider)
      ? const SizedBox.shrink()
      : CustomSubtitleView(
          controller: widget.controller,
          configuration: SubtitleViewConfiguration(
            style: subtitleTextStyle(ref),
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              24 + (widget.raised ? _lift : 0),
            ),
          ),
        );
}
