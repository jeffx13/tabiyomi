import 'dart:convert';

enum BarOf { manga, book, player, audio }

const barButtonDefaults = <BarOf, Map<String, bool>>{
  BarOf.manga: {
    'chapters': true,
    'pages': true,
    'mode': true,
    'crop': true,
    'double': true,
    'autoScroll': true,
    'lock': true,
    'settings': true,
    'rotate': false,
    'brightness': false,
    'bookmark': false,
    'savePage': false,
    'share': false,
    'webView': false,
    'translate': false,
  },
  BarOf.book: {
    'contents': true,
    'text': true,
    'search': true,
    'listen': true,
    'translate': true,
    'lock': true,
    'highlights': false,
    'autoScroll': false,
    'rotate': false,
    'brightness': false,
    'bookmark': false,
    'pictures': false,
    'story': false,
    'webView': false,
    'details': false,
    'fullscreen': false,
  },
  BarOf.player: {
    'lineBack': true,
    'lineAgain': true,
    'lineNext': true,
    'skip': true,
    'danmaku': true,
    'quality': false,
    'subtitle': true,
    'audio': false,
    'speed': true,
    'fit': false,
    'settings': true,
    'full': true,
    'frameBack': false,
    'frameForward': false,
  },
  BarOf.audio: {
    'chapters': true,
    'text': true,
    'speed': true,
    'sleep': true,
    'lock': true,
    'settings': true,
    'skip': false,
    'danmaku': false,
    'quality': false,
    'subtitle': false,
    'audio': false,
    'full': false,
  },
};

const fixedBarButtons = {'settings'};

class BarButtons {
  const BarButtons(this.order, this.off);

  factory BarButtons.merge(
    BarOf bar, {
    Iterable<String> order = const [],
    Iterable<String> off = const [],
  }) {
    final defaults = barButtonDefaults[bar]!;
    final merged = {...order.where(defaults.containsKey)}.toList();
    final left = {...off.where(defaults.containsKey)};
    var before = -1;
    for (final MapEntry(key: id, value: on) in defaults.entries) {
      var at = merged.indexOf(id);
      if (at < 0) {
        at = before + 1;
        merged.insert(at, id);
        if (!on) left.add(id);
      }
      before = at;
    }
    return BarButtons(merged, left..removeAll(fixedBarButtons));
  }

  factory BarButtons.of(BarOf bar, String? stored) {
    final kept = _decode(stored)[bar.name] as Map<String, dynamic>?;
    return BarButtons.merge(
      bar,
      order: (kept?['order'] as List?)?.cast<String>() ?? const [],
      off: (kept?['off'] as List?)?.cast<String>() ?? const [],
    );
  }

  final List<String> order;
  final Set<String> off;

  List<String> get shown => [
    for (final id in order)
      if (!off.contains(id)) id,
  ];

  List<String> get leftOut => [
    for (final id in order)
      if (off.contains(id)) id,
  ];

  BarButtons withShown(String id, bool shown) => BarButtons(
    order,
    shown || fixedBarButtons.contains(id)
        ? ({...off}..remove(id))
        : {...off, id},
  );

  BarButtons moved(List<String> listed, int from, int to) {
    final moved = [...listed];
    moved.insert(to, moved.removeAt(from));
    var next = 0;
    return BarButtons([
      for (final id in order) listed.contains(id) ? moved[next++] : id,
    ], off);
  }

  static String store(String? stored, BarOf bar, BarButtons? buttons) {
    final all = _decode(stored);
    if (buttons == null) {
      all.remove(bar.name);
    } else {
      all[bar.name] = {
        'order': buttons.order,
        'off': [...buttons.off],
      };
    }
    return jsonEncode(all);
  }

  static Map<String, dynamic> _decode(String? stored) =>
      stored == null ? {} : jsonDecode(stored) as Map<String, dynamic>;
}
