import 'dart:async';

import 'package:mangayomi/modules/player/lines/player_lines.dart';
import 'package:mangayomi/modules/player/lines/word_at.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/subtitles/plain_subtitle.dart';
import 'package:mangayomi/services/subtitles/subtitle_lines.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video_controls/src/controls/extensions/duration.dart';
import 'package:shiori/shiori.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class ShownLines extends ChangeNotifier {
  ShownLines(this.lines, this._delay) {
    lines.addListener(_load);
    lines.heard.addListener(_load);
    _delay.addListener(_retimed);
    _watching = [
      lines.player.stream.position.listen((_) {
        if (_nowSaid() != now) _retimed();
      }),
      lines.player.stream.track.listen((_) => _load()),
    ];
    _load();
  }

  final PlayerLines lines;

  final TextEditingController _delay;
  late final List<StreamSubscription<Object?>> _watching;
  bool _disposed = false;

  FirstLines? get got => _got;
  FirstLines? _got;

  List<(SubtitleLine, String)> get listed => _listed;
  List<(SubtitleLine, String)> _listed = const [];

  int get now => _now;
  int _now = -1;

  String get query => _query;
  String _query = '';
  set query(String value) {
    _query = value.trim().toLowerCase();
    _list();
  }

  Duration timeOf(int i) => lines.timeInVideo(_listed[i].$1.start);

  int _reads = 0;

  Future<void> _load() async {
    final read = ++_reads;
    final got = await lines.firstLines();
    if (_disposed || read != _reads) return;
    _got = got;
    _list();
  }

  void _list() {
    final plain = lines.learning().plainSubtitles;
    _listed = [
      for (final line in _got?.lines ?? const <SubtitleLine>[])
        if ((plain ? plainSubtitle(line.text) : line.text).replaceAll('\n', ' ')
            case final text
            when text.isNotEmpty && text.toLowerCase().contains(_query))
          (line, text),
    ];
    _retimed();
  }

  int _nowSaid() {
    // A seek lands slightly before the line
    final at = lines.player.state.position + ShioriMotion.fast;
    return _listed.lastIndexWhere((l) => lines.timeInVideo(l.$1.start) <= at);
  }

  void _retimed() {
    _now = _nowSaid();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    lines.removeListener(_load);
    lines.heard.removeListener(_load);
    _delay.removeListener(_retimed);
    for (final watched in _watching) {
      watched.cancel();
    }
    super.dispose();
  }
}

String? linesNote(BuildContext context, LinesFound? found) => switch (found) {
  LinesFound.none => context.l10n.learning_lines_none,
  LinesFound.pictures => context.l10n.learning_lines_pictures,
  LinesFound.soFar => context.l10n.learning_lines_so_far,
  _ => null,
};

class LineList extends StatefulWidget {
  const LineList({
    super.key,
    required this.shown,
    required this.onTap,
    this.still = false,
  });

  final ShownLines shown;
  final ValueChanged<SubtitleLine> onTap;

  final bool still;

  @override
  State<LineList> createState() => _LineListState();
}

class _LineListState extends State<LineList> {
  final _list = ListController();
  final _scroll = ScrollController();
  int _now = -1;

  bool _find = true;

  @override
  void dispose() {
    _list.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _follow() {
    if (widget.shown.query.isNotEmpty) {
      _find = true;
      return;
    }
    final now = widget.shown.now, was = _now, find = _find;
    if (now == was && !find) return;
    _now = now;
    if (now < 0) return;
    _find = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_list.isAttached || now >= _list.numberOfItems) return;
      final seen = _list.visibleRange;
      bool sees(int line) => seen != null && line >= seen.$1 && line <= seen.$2;
      if (!find && (seen != null && !sees(was) || widget.still && sees(now))) {
        return;
      }
      _list.jumpToItem(index: now, scrollController: _scroll, alignment: 0.4);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.shown,
    builder: (context, _) {
      final shown = widget.shown;
      final got = shown.got;
      if (got == null) return const ShioriLoading();
      _follow();
      if (shown.listed.isEmpty) {
        return Center(
          child: SingleChildScrollView(
            child: ShioriEmptyState(
              mood: ShioriMood.searching,
              title: got.lines.isEmpty
                  ? linesNote(context, got.found) ?? context.l10n.no_result
                  : context.l10n.no_result,
              compact: true,
            ),
          ),
        );
      }
      return SuperListView.builder(
        listController: _list,
        controller: _scroll,
        padding: const EdgeInsets.only(bottom: ShioriSpace.s8),
        itemCount: shown.listed.length,
        itemBuilder: (context, i) => _Line(
          at: shown.timeOf(i),
          of: shown.lines.player.state.duration,
          text: shown.listed[i].$2,
          now: i == shown.now,
          onTap: () => widget.onTap(shown.listed[i].$1),
        ),
      );
    },
  );
}

class _Line extends StatelessWidget {
  const _Line({
    required this.at,
    required this.of,
    required this.text,
    required this.now,
    required this.onTap,
  });

  final Duration at;
  final Duration of;
  final String text;
  final bool now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final time = at.isNegative ? Duration.zero : at;
    return Semantics(
      selected: now,
      child: Material(
        color: now ? tokens.color.chosen : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ShioriSpace.s16,
              vertical: ShioriSpace.s12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              spacing: ShioriSpace.s12,
              children: [
                Text(
                  time.label(reference: of),
                  style: tokens.caption.copyWith(
                    color: tokens.color.fgMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Expanded(
                  child: Text(
                    text,
                    textDirection: directionOf(text),
                    textAlign: Directionality.of(context) == TextDirection.rtl
                        ? TextAlign.right
                        : TextAlign.left,
                    style: tokens.text.row.copyWith(
                      color: tokens.color.fg,
                      fontWeight: now ? FontWeight.w700 : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
