import 'package:mangayomi/modules/player/lines/line_list.dart';
import 'package:mangayomi/modules/player/lines/player_lines.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/modules/player/widgets/settings/settings_rows.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/subtitles/subtitle_lines.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class SubtitleTiming extends StatefulWidget {
  const SubtitleTiming({
    super.key,
    required this.lines,
    required this.delay,
    required this.speed,
    this.secondMs,
    this.onSecond,
    this.onBack,
  });

  final PlayerLines lines;

  final TextEditingController delay;
  final TextEditingController speed;

  final int? secondMs;
  final ValueChanged<int>? onSecond;
  final VoidCallback? onBack;

  @override
  State<SubtitleTiming> createState() => _SubtitleTimingState();
}

class _SubtitleTimingState extends State<SubtitleTiming> {
  late final _shown = ShownLines(widget.lines, widget.delay);

  late final _delay = TextEditingController(text: _signed(_ms));
  late final _speed = TextEditingController(text: _short(_rate));
  late int _secondMs = widget.secondMs ?? 0;
  late final _second = TextEditingController(text: _signed(_secondMs));

  int? _before;

  bool _more = false;

  int get _ms => int.tryParse(widget.delay.text) ?? 0;
  double get _rate => (double.tryParse(widget.speed.text) ?? 1).clamp(0.1, 10);

  static String _signed(int ms) => '${ms > 0 ? '+' : ''}${_short(ms / 1000)}';

  static String _short(double value) =>
      value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  static double? _typed(String text) =>
      double.tryParse(text.trim().replaceFirst(',', '.'));

  void _setDelay(int ms) {
    widget.delay.text = '$ms';
    _delay.text = _signed(ms);
  }

  void _setSecond(int ms) {
    _secondMs = ms;
    _second.text = _signed(ms);
    widget.onSecond!(ms);
  }

  void _setSpeed(double speed) {
    widget.speed.text = speed.clamp(0.1, 10).toStringAsFixed(2);
    _speed.text = _short(_rate);
  }

  void _heard(SubtitleLine line) {
    final lines = widget.lines;
    final late = lines.player.state.position - lines.timeInVideo(line.start);
    setState(() => _before ??= _ms);
    _setDelay(_ms + late.inMilliseconds);
  }

  void _reset() {
    setState(() => _before = null);
    _setDelay(0);
    _setSpeed(1);
    if (widget.onSecond != null) _setSecond(0);
  }

  @override
  void dispose() {
    _shown.dispose();
    _delay.dispose();
    _speed.dispose();
    _second.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _more ? _rest(context) : _first(context);

  Widget _first(BuildContext context) {
    final tokens = context.shiori;
    final l10n = context.l10n;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PicturePanel(
      title: l10n.subtitle_timing,
      onBack: widget.onBack,
      trailing: IconButton(
        tooltip: l10n.reset,
        color: tokens.color.fgMuted,
        onPressed: _reset,
        icon: const Icon(Symbols.restart_alt_rounded),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _steps(context),
          if (!typing) _hint(context),
          Expanded(
            child: LineList(shown: _shown, onTap: _heard, still: true),
          ),
          if (!typing) ...[
            Divider(height: 1, color: tokens.color.hairline),
            ShioriSettingRow(
              title: l10n.subtitle_speed,
              value: '${_short(_rate)}×',
              arrow: true,
              onTap: () => setState(() => _more = true),
            ),
            if (widget.onSecond != null)
              ShioriSettingRow(
                title: l10n.subtitle_second_delay,
                value: '${_signed(_secondMs)} s',
                arrow: true,
                onTap: () => setState(() => _more = true),
              ),
          ],
        ],
      ),
    );
  }

  Widget _steps(BuildContext context) {
    final l10n = context.l10n;
    Widget step(int ms) => Expanded(
      child: _Step(
        '${ms > 0 ? '+' : '−'}${_short(ms.abs() / 1000)}',
        label: '${l10n.subtitle_delay} ${_signed(ms)} s',
        onTap: () => _setDelay(_ms + ms),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s12,
        vertical: ShioriSpace.s4,
      ),
      child: Row(
        textDirection: TextDirection.ltr,
        spacing: ShioriSpace.s4,
        children: [
          step(-1000),
          step(-100),
          SizedBox(
            width: 84,
            child: Center(
              child: IntrinsicWidth(
                child: SettingsNumberField(
                  label: l10n.subtitle_delay,
                  controller: _delay,
                  suffix: ' s',
                  style: context.shiori.text.section,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                    decimal: true,
                  ),
                  onTyped: (text) =>
                      _setDelay(((_typed(text) ?? _ms / 1000) * 1000).round()),
                ),
              ),
            ),
          ),
          step(100),
          step(1000),
        ],
      ),
    );
  }

  Widget _hint(BuildContext context) {
    final tokens = context.shiori;
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: _shown,
      builder: (context, _) {
        final got = _shown.got;
        if (got == null || got.lines.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsetsDirectional.only(
            start: ShioriSpace.s16,
            end: ShioriSpace.s4,
          ),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
                  child: Text(
                    [
                      l10n.learning_tap_heard,
                      ?linesNote(context, got.found),
                    ].join('\n'),
                    style: tokens.caption,
                  ),
                ),
              ),
              if (_before case final before?)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: tokens.color.fg),
                  onPressed: () {
                    _setDelay(before);
                    setState(() => _before = null);
                  },
                  child: Text(l10n.undo),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _rest(BuildContext context) {
    final l10n = context.l10n;
    return PicturePanel(
      title: l10n.subtitle_timing,
      onBack: () => setState(() => _more = false),
      children: [
        SettingsStepperRow(
          label: l10n.subtitle_speed,
          controller: _speed,
          suffix: '×',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onDecrement: () => _setSpeed(_rate - 0.01),
          onIncrement: () => _setSpeed(_rate + 0.01),
          onTyped: (text) => _setSpeed(_typed(text) ?? _rate),
        ),
        if (widget.onSecond != null)
          SettingsStepperRow(
            label: l10n.subtitle_second_delay,
            controller: _second,
            suffix: 's',
            keyboardType: const TextInputType.numberWithOptions(
              signed: true,
              decimal: true,
            ),
            onDecrement: () => _setSecond(_secondMs - 100),
            onIncrement: () => _setSecond(_secondMs + 100),
            onTyped: (text) =>
                _setSecond(((_typed(text) ?? _secondMs / 1000) * 1000).round()),
          ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.text, {required this.label, required this.onTap});

  final String text;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: tokens.color.ink2,
        borderRadius: BorderRadius.circular(ShioriShape.cover),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: tokens.density.minTarget,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text,
                  textDirection: TextDirection.ltr,
                  style: tokens.text.row.copyWith(
                    color: tokens.color.fg,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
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
