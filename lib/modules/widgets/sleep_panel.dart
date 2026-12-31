import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/utils/duration_text.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/sleep_timer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

typedef SleepStop = ({
  SleepEnd end,
  int chapters,
  String? name,
  Duration? length,
  Duration? left,
});

const sleepCounts = [1, 2, 3, 5, 10];

Sleep sleepAt(SleepStop stop) => Sleep.at(
  stop.end,
  chapters: stop.chapters,
  length: stop.length,
  left: stop.left,
);

String withStop(String? book, DateTime? stop) => [
  ?book,
  if (stop != null)
    if (navigatorKey.currentContext case final app?)
      localizedMessage(
        (l10n) => l10n.sleep_stops_at_time(timeOfDay(app, stop)),
      ),
].join(' · ');

const _stops = <int>[
  0,
  5,
  10,
  15,
  20,
  25,
  30,
  35,
  40,
  45,
  50,
  55,
  60,
  75,
  90,
  105,
  120,
];

double _placeOf(Duration time) {
  final minutes = time.inMilliseconds / Duration.millisecondsPerMinute;
  for (var i = 1; i < _stops.length; i++) {
    if (minutes > _stops[i]) continue;
    final (from, to) = (_stops[i - 1], _stops[i]);
    return i - 1 + (minutes - from) / (to - from);
  }
  return _stops.length - 1;
}

class SleepPanel extends ConsumerStatefulWidget {
  const SleepPanel({
    super.key,
    required this.timer,
    required this.stops,
    required this.after,
    required this.onSet,
    this.episodes = false,
  });

  final SleepTimer timer;

  final bool episodes;

  final List<SleepStop> Function() stops;

  final String? Function() after;

  final ValueChanged<Sleep?> onSet;

  @override
  ConsumerState<SleepPanel> createState() => _SleepPanelState();
}

class _SleepPanelState extends ConsumerState<SleepPanel> {
  int? _dragged;

  late bool _byChapters = switch (widget.timer.value) {
    null => ref.read(sleepChaptersStateProvider) != null,
    final sleep => sleep.end != null,
  };

  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  String _said(AppLocalizations l10n, Sleep sleep, Duration left) =>
      left == sleep.length ? listeningTime(l10n, left) : countdown(l10n, left);

  void _setMinutes(int minutes) {
    if (minutes <= 0) return widget.onSet(null);
    ref.read(sleepMinutesStateProvider.notifier).set(minutes);
    ref.read(sleepChaptersStateProvider.notifier).set(null);
    widget.onSet(Sleep.after(Duration(minutes: minutes)));
  }

  static int _kept(SleepStop stop) =>
      stop.end == SleepEnd.file ? 0 : stop.chapters;

  void _setStop(SleepStop stop) {
    ref.read(sleepChaptersStateProvider.notifier).set(_kept(stop));
    widget.onSet(sleepAt(stop));
  }

  @override
  Widget build(BuildContext context) {
    final last = Duration(minutes: ref.watch(sleepMinutesStateProvider));
    return ValueListenableBuilder<Sleep?>(
      valueListenable: widget.timer,
      builder: (context, sleep, _) => _build(context, sleep, last),
    );
  }

  Widget _build(BuildContext context, Sleep? sleep, Duration last) {
    final tokens = context.shiori;
    final l10n = context.l10n;
    final stops = widget.stops();
    final byChapters = _byChapters && stops.isNotEmpty;
    final was = ref.watch(sleepChaptersStateProvider);
    final again =
        stops.where((s) => _kept(s) == was).firstOrNull ?? stops.firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _edge,
        ShioriSpace.s8,
        _edge,
        ShioriSpace.s12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _inMargin([
            MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.book_sleep_timer,
                      style: tokens.text.section.copyWith(
                        color: tokens.color.fg,
                      ),
                    ),
                  ),
                  Switch(
                    value: sleep != null,
                    onChanged: (on) => !on
                        ? widget.onSet(null)
                        : byChapters
                        ? _setStop(again!)
                        : _setMinutes(last.inMinutes),
                  ),
                ],
              ),
            ),
            const SizedBox(height: ShioriSpace.s4),
            if (stops.isNotEmpty) ...[
              ShioriSegmentedControl(
                segments: [
                  ShioriSegment(value: false, label: l10n.sleep_time),
                  ShioriSegment(
                    value: true,
                    label: widget.episodes ? l10n.episodes : l10n.chapters,
                  ),
                ],
                selected: byChapters,
                onSelected: (chapters) =>
                    setState(() => _byChapters = chapters),
              ),
              const SizedBox(height: ShioriSpace.s12),
            ],
          ]),
          IndexedStack(
            index: byChapters ? 1 : 0,
            children: [
              _time(context, sleep?.end == null ? sleep : null, last),
              _inMargin(_chapters(context, sleep, stops, again)),
            ],
          ),
        ],
      ),
    );
  }

  bool get _large => MediaQuery.textScalerOf(context).scale(1) > 1.3;

  Widget _time(BuildContext context, Sleep? sleep, Duration last) {
    final c = context.shiori.color;
    final l10n = context.l10n;
    final large = _large;
    final dragged = switch (_dragged) {
      final at? => Duration(minutes: _stops[at]),
      null => null,
    };
    final shown = dragged == null
        ? sleep
        : dragged == Duration.zero
        ? null
        : Sleep.after(dragged);
    final stopsAt = shown == null
        ? null
        : dragged == null
        ? widget.timer.stopsAt
        : widget.timer.clock().add(dragged);
    final left = shown?.left;
    final facts = [
      _Fact(
        name: l10n.sleep_time_left,
        value: left == null ? '–' : _said(l10n, shown!, left),
        mark: c.accent,
        across: large,
      ),
      _Fact(
        name: l10n.sleep_set_for,
        value: listeningTime(l10n, shown?.length ?? last),
        mark: c.accent.withValues(alpha: _setAlpha),
        across: large,
      ),
      _Fact(
        name: l10n.sleep_stops_at,
        value: stopsAt == null ? '–' : timeOfDay(context, stopsAt),
        across: large,
      ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _inMargin([
          if (large)
            ...facts
          else
            LayoutBuilder(
              builder: (context, room) => FittedBox(
                fit: BoxFit.scaleDown,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: room.maxWidth),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: ShioriSpace.s16,
                    children: facts,
                  ),
                ),
              ),
            ),
        ]),
        _slider(context, shown, left ?? dragged ?? last),
      ],
    );
  }

  List<Widget> _chapters(
    BuildContext context,
    Sleep? sleep,
    List<SleepStop> stops,
    SleepStop? again,
  ) {
    final tokens = context.shiori;
    final l10n = context.l10n;
    final on = sleep?.end != null;
    String count(int n) =>
        widget.episodes ? l10n.n_episodes(n) : l10n.n_chapters(n);
    final boxes = [
      for (final stop in stops)
        _Box(
          text: stop.name ?? '${stop.chapters}',
          said: stop.name ?? count(stop.chapters),
          chosen:
              on && stop.end == sleep!.end && stop.chapters == sleep.chapters,
          last: sleep == null && stop == again,
          onTap: () => _setStop(stop),
        ),
    ];
    final left = on ? sleep!.left : null;
    final stopsAt = left == null ? null : widget.timer.stopsAt;
    return [
      if (_large)
        Wrap(
          spacing: ShioriSpace.s8,
          runSpacing: ShioriSpace.s8,
          children: boxes,
        )
      else
        Row(
          spacing: ShioriSpace.s8,
          children: [
            for (final (i, stop) in stops.indexed)
              Expanded(flex: stop.name == null ? 3 : 5, child: boxes[i]),
          ],
        ),
      const SizedBox(height: ShioriSpace.s12),
      MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (on)
              Text(
                switch (widget.after()) {
                  final name? => l10n.sleep_stops_after(name),
                  null => count(sleep!.toGo),
                },
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: tokens.text.row.copyWith(color: tokens.color.fg),
              )
            else if (stops.firstOrNull?.name == null)
              Text(
                widget.episodes
                    ? l10n.sleep_one_is_episode
                    : l10n.sleep_one_is_chapter,
                style: tokens.caption,
              ),
            if (stopsAt != null)
              Text(
                l10n.sleep_in_at(
                  listeningTime(l10n, left!),
                  timeOfDay(context, stopsAt),
                ),
                style: tokens.caption.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
      ),
    ];
  }

  static const _edge = ShioriSpace.s4;
  static const _past = ShioriSpace.s12;

  Widget _inMargin(List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: _past),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _slider(BuildContext context, Sleep? sleep, Duration time) {
    final c = context.shiori.color;
    final l10n = context.l10n;
    final on = sleep != null;
    final left = _placeOf(time);
    final minutes = time.inMilliseconds / Duration.millisecondsPerMinute;
    final less = _stops.lastIndexWhere((stop) => stop < minutes);
    final more = _stops.indexWhere((stop) => stop > minutes + 1);
    String said(int minutes) => listeningTime(l10n, Duration(minutes: minutes));
    Widget step(IconData icon, String name, int to) => IconButton(
      tooltip: name,
      color: c.fgMuted,
      onPressed: to < 1 ? null : () => _setMinutes(_stops[to]),
      icon: Icon(icon),
    );
    final set = sleep == null ? null : _placeOf(sleep.length!);
    return Row(
      children: [
        step(Symbols.remove_rounded, l10n.decrease, less),
        const SizedBox(width: _past),
        Expanded(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: left),
            duration: _dragged == null
                ? ShioriMotion.of(context, ShioriMotion.standard)
                : Duration.zero,
            curve: ShioriMotion.standardCurve,
            builder: (context, left, _) => SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 6,
                trackShape: const _SleepTrack(),
                thumbShape: _Moon(
                  lit: sleep?.share ?? 1,
                  light: c.accent,
                  dark: c.ink3,
                  glow: on ? 0.3 : 0.12,
                ),
                overlayShape: const RoundSliderOverlayShape(),
                overlayColor: Colors.transparent,
                activeTrackColor: on
                    ? c.accent
                    : c.accent.withValues(alpha: 0.5),
                secondaryActiveTrackColor: c.accent.withValues(
                  alpha: _setAlpha,
                ),
                inactiveTrackColor: c.fg.withValues(alpha: 0.13),
              ),
              child: Semantics(
                slider: true,
                label: l10n.sleep_time_left,
                value: sleep?.left == null
                    ? l10n.off
                    : _said(l10n, sleep!, sleep.left!),
                increasedValue: more < 1 ? null : said(_stops[more]),
                decreasedValue: less < 1 ? null : said(_stops[less]),
                onIncrease: more < 1 ? null : () => _setMinutes(_stops[more]),
                onDecrease: less < 1 ? null : () => _setMinutes(_stops[less]),
                excludeSemantics: true,
                child: Slider(
                  max: _stops.length - 1,
                  value: left,
                  secondaryTrackValue: set,
                  allowedInteraction: shioriSliderInteraction,
                  onChanged: (at) => setState(() => _dragged = at.round()),
                  onChangeEnd: (at) {
                    setState(() => _dragged = null);
                    _setMinutes(_stops[at.round()]);
                  },
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: _past),
        step(Symbols.add_rounded, l10n.increase, more),
      ],
    );
  }
}

const _setAlpha = 0.42;

class _Fact extends StatelessWidget {
  const _Fact({
    required this.name,
    required this.value,
    this.mark,
    required this.across,
  });

  final String name, value;
  final Color? mark;

  final bool across;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final names = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (mark case final mark?)
          Container(
            width: 10,
            height: 5,
            margin: const EdgeInsetsDirectional.only(end: 6),
            decoration: ShapeDecoration(
              color: mark,
              shape: const StadiumBorder(),
            ),
          ),
        Flexible(child: Text(name, style: tokens.caption)),
      ],
    );
    final number = Text(
      value,
      style: tokens.text.section.copyWith(
        color: c.fg,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return MergeSemantics(
      child: across
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s4),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: ShioriSpace.s8,
                children: [names, number],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [names, number],
            ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.text,
    required this.said,
    required this.chosen,
    required this.last,
    required this.onTap,
  });

  final String text, said;

  final bool chosen, last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final shape = BorderRadius.circular(ShioriShape.card);
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      label: said,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: chosen
            ? c.accent
            : last
            ? c.chosen
            : c.fg.withValues(alpha: 0.06),
        borderRadius: shape,
        child: InkWell(
          borderRadius: shape,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s8),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    text,
                    maxLines: 1,
                    style: tokens.text.row.copyWith(
                      color: chosen ? c.onAccent : c.fg,
                      fontWeight: chosen ? FontWeight.w700 : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SleepTrack extends RoundedRectSliderTrackShape {
  const _SleepTrack();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) => super.getPreferredRect(
    parentBox: parentBox,
    offset: offset,
    sliderTheme: sliderTheme.copyWith(
      overlayShape: SliderComponentShape.noOverlay,
    ),
    isEnabled: isEnabled,
    isDiscrete: isDiscrete,
  );

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 0,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: 0,
    );
    if (secondaryOffset == null) return;
    final beyond = secondaryOffset.dx - thumbCenter.dx;
    if ((textDirection == TextDirection.rtl ? -beyond : beyond) <= 0) return;
    context.canvas.drawCircle(
      secondaryOffset,
      sliderTheme.trackHeight! / 2,
      Paint()..color = sliderTheme.activeTrackColor!,
    );
  }
}

class _Moon extends SliderComponentShape {
  const _Moon({
    required this.lit,
    required this.light,
    required this.dark,
    required this.glow,
  });

  final double lit, glow;
  final Color light, dark;

  static const _size = 26.0;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(_size);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final disc = Rect.fromCenter(center: center, width: _size, height: _size);
    canvas
      ..drawCircle(
        center,
        _size * 0.7,
        Paint()
          ..color = light.withValues(alpha: glow)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      )
      ..drawOval(disc, Paint()..color = dark)
      ..drawOval(
        disc.deflate(0.6),
        Paint()
          ..color = light.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      )
      ..drawPath(moonPhase(disc, lit), Paint()..color = light);
  }
}

Path moonPhase(Rect disc, double lit) {
  final edge = disc.width * (0.5 - lit);
  return Path()
    ..moveTo(disc.center.dx, disc.top)
    ..arcTo(disc, -math.pi / 2, -math.pi, false)
    ..arcTo(
      Rect.fromCenter(
        center: disc.center,
        width: edge.abs() * 2,
        height: disc.height,
      ),
      math.pi / 2,
      edge >= 0 ? math.pi : -math.pi,
      false,
    )
    ..close();
}

class SleepGlyph extends ConsumerWidget {
  const SleepGlyph(this.timer, {super.key});

  final SleepTimer timer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.shiori;
    final c = tokens.color;
    final last = ref.watch(sleepMinutesStateProvider);
    Widget number(String text, {required double size}) => Text(
      text,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
      style: tokens.text.badge.copyWith(
        color: c.fg,
        fontSize: tokens.scaled(size),
        height: 1,
        letterSpacing: -0.3,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return ValueListenableBuilder<Sleep?>(
      valueListenable: timer,
      builder: (context, sleep, _) {
        if (sleep == null) {
          return SizedBox(
            width: tokens.scaled(40),
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Icon(Symbols.bedtime_rounded),
                Positioned(
                  left: tokens.scaled(22),
                  top: tokens.scaled(1),
                  child: number('$last', size: 10.5),
                ),
              ],
            ),
          );
        }
        final parts = sleep.chapters;
        final minutes = sleep.minutes;
        return SizedBox.square(
          dimension: tokens.scaled(27),
          child: CustomPaint(
            painter: _Ring(
              left: sleep.share,
              parts: parts,
              color: c.accent,
              track: c.accent.withValues(alpha: 0.22),
            ),
            child: Padding(
              padding: EdgeInsets.all(tokens.scaled(4)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: parts > 1
                    ? number('${sleep.toGo}', size: 11.5)
                    : minutes == null
                    ? Icon(Symbols.bedtime_rounded, fill: 1, color: c.fg)
                    : number(
                        minutes <= 120
                            ? '$minutes'
                            : context.l10n.duration_hours(
                                (minutes / 60).ceil(),
                              ),
                        size: 11.5,
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring({
    required this.left,
    required this.parts,
    required this.color,
    required this.track,
  });

  final double left;
  final int parts;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 2.5;
    final box = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    if (parts > 1) {
      const gap = math.pi / 14;
      final part = math.pi * 2 / parts;
      paint.strokeCap = StrokeCap.butt;
      for (var i = 0; i < parts; i++) {
        canvas.drawArc(
          box,
          -math.pi / 2 + part * i + gap / 2,
          part - gap,
          false,
          paint..color = i < (left * parts).round() ? color : track,
        );
      }
      return;
    }
    canvas
      ..drawOval(box, paint..color = track)
      ..drawArc(
        box,
        -math.pi / 2,
        math.pi * 2 * left,
        false,
        paint..color = color,
      );
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.left != left ||
      old.parts != parts ||
      old.color != color ||
      old.track != track;
}
