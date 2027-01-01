import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/file_size.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shiori/shiori.dart';

const loadingStuckAfter = Duration(seconds: 15);

class LoadingNote extends StatefulWidget {
  const LoadingNote({
    super.key,
    required this.shown,
    required this.player,
    this.fetching,
    this.onServers,
  });

  final bool shown;
  final Player player;

  final ValueListenable<bool>? fetching;

  final VoidCallback? onServers;

  @override
  State<LoadingNote> createState() => _LoadingNoteState();
}

class _LoadingNoteState extends State<LoadingNote> {
  Timer? _tick;

  int _speed = 0;
  int _still = 0;
  Duration? _position, _buffer;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(LoadingNote old) {
    super.didUpdateWidget(old);
    _follow();
  }

  void _follow() {
    if (!widget.shown) {
      _tick?.cancel();
      _tick = null;
      _speed = _still = 0;
      _position = _buffer = null;
    } else {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => _look());
    }
  }

  void _look() {
    final PlayerState(:position, :buffer) = widget.player.state;
    final moved = position != _position || buffer != _buffer || _speed > 0;
    setState(() {
      _still = moved ? 0 : _still + 1;
      _position = position;
      _buffer = buffer;
    });
    // Don't await: a busy mpv answers late and the seconds must still count
    unawaited(_readSpeed());
  }

  Future<void> _readSpeed() async {
    if (widget.player.platform case final NativePlayer mpv) {
      final speed = int.tryParse(await mpv.getProperty('cache-speed')) ?? 0;
      if (mounted && widget.shown) setState(() => _speed = speed);
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.shown) return const SizedBox.shrink();
    final l10n = context.l10n;
    final style = context.shiori.text.meta.copyWith(
      color: Colors.white,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final fetching = widget.fetching?.value ?? false;
    final said = fetching
        ? l10n.player_finding_video
        : _speed > 0
        ? '${l10n.loading} · ${_speed.formattedFileSize()}/s'
        : l10n.loading;
    return CustomSingleChildLayout(
      delegate: const _UnderRing(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: ShioriSpace.s8,
        children: [
          IgnorePointer(
            child: Semantics(
              liveRegion: true,
              child: DecoratedBox(
                decoration: const ShapeDecoration(
                  color: ShioriScrim.underText,
                  shape: StadiumBorder(),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: ShioriSpace.s12,
                    vertical: ShioriSpace.s4,
                  ),
                  child: Text(said, textAlign: TextAlign.center, style: style),
                ),
              ),
            ),
          ),
          if (!fetching &&
              _still >= loadingStuckAfter.inSeconds &&
              widget.onServers != null)
            TextButton.icon(
              onPressed: widget.onServers,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: ShioriScrim.underText,
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Symbols.dns_rounded),
              label: Text(l10n.player_other_servers, style: style),
            ),
        ],
      ),
    );
  }
}

class _UnderRing extends SingleChildLayoutDelegate {
  const _UnderRing();

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) =>
      Offset((size.width - child.width) / 2, size.height / 2 + 36);

  @override
  bool shouldRelayout(_UnderRing old) => false;
}
