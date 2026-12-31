import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'key_bindings.g.dart';

enum ReaderShortcut {
  previousPage,
  nextPage,
  previousChapter,
  nextChapter,
  toggleBars,
  fullScreen,
  zoomIn,
  zoomOut,
  zoomReset,
  leave,
  showShortcuts,
}

enum PlayerShortcut {
  playPause,
  seekBackShort,
  seekForwardShort,
  seekBackLong,
  seekForwardLong,
  skipIntro,
  previousFrame,
  nextFrame,
  lineBack,
  lineAgain,
  lineNext,
  volumeUp,
  volumeDown,
  mute,
  previousEpisode,
  nextEpisode,
  fullScreen,
  exitFullScreen,
  shaders,
  shadersOff,
  showShortcuts,
}

class KeyCombo {
  final LogicalKeyboardKey key;
  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  const KeyCombo(
    this.key, {
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  factory KeyCombo.pressed(LogicalKeyboardKey key) {
    final k = HardwareKeyboard.instance;
    return KeyCombo(
      key,
      control: k.isControlPressed,
      shift: k.isShiftPressed,
      alt: k.isAltPressed,
      meta: k.isMetaPressed,
    );
  }

  bool get isModifier => _modifiers.contains(key);

  static final _modifiers = {
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
  };

  SingleActivator get activator => SingleActivator(
    key,
    control: control,
    shift: shift,
    alt: alt,
    meta: meta,
  );

  String get label => [
    if (control) 'Ctrl',
    if (shift) '⇧',
    if (alt) 'Alt',
    if (meta) 'Meta',
    switch (key) {
      LogicalKeyboardKey.arrowUp => '↑',
      LogicalKeyboardKey.arrowDown => '↓',
      LogicalKeyboardKey.arrowLeft => '←',
      LogicalKeyboardKey.arrowRight => '→',
      LogicalKeyboardKey.space => 'Space',
      LogicalKeyboardKey.escape => 'Esc',
      LogicalKeyboardKey.backspace => '⌫',
      LogicalKeyboardKey.pageUp => 'Page ↑',
      LogicalKeyboardKey.pageDown => 'Page ↓',
      LogicalKeyboardKey.equal ||
      LogicalKeyboardKey.add ||
      LogicalKeyboardKey.numpadAdd => '+',
      LogicalKeyboardKey.minus || LogicalKeyboardKey.numpadSubtract => '−',
      LogicalKeyboardKey.numpad0 => '0',
      final key => key.keyLabel.isNotEmpty ? key.keyLabel : '?',
    },
  ].join(' ');

  String encode() => [
    if (control) 'c',
    if (shift) 's',
    if (alt) 'a',
    if (meta) 'm',
    key.keyId,
  ].join('+');

  static KeyCombo? decode(String text) {
    final parts = text.split('+');
    final id = int.tryParse(parts.last);
    if (id == null) return null;
    return KeyCombo(
      LogicalKeyboardKey.findKeyByKeyId(id) ?? LogicalKeyboardKey(id),
      control: parts.contains('c'),
      shift: parts.contains('s'),
      alt: parts.contains('a'),
      meta: parts.contains('m'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KeyCombo &&
      other.key == key &&
      other.control == control &&
      other.shift == shift &&
      other.alt == alt &&
      other.meta == meta;

  @override
  int get hashCode => Object.hash(key, control, shift, alt, meta);
}

typedef KeyBindings = Map<Enum, List<KeyCombo>>;

const defaultKeyBindings = <Enum, List<KeyCombo>>{
  ReaderShortcut.previousPage: [
    KeyCombo(LogicalKeyboardKey.arrowLeft),
    KeyCombo(LogicalKeyboardKey.arrowUp),
    KeyCombo(LogicalKeyboardKey.space, shift: true),
  ],
  ReaderShortcut.nextPage: [
    KeyCombo(LogicalKeyboardKey.arrowRight),
    KeyCombo(LogicalKeyboardKey.arrowDown),
    KeyCombo(LogicalKeyboardKey.space),
  ],
  ReaderShortcut.previousChapter: [
    KeyCombo(LogicalKeyboardKey.keyP),
    KeyCombo(LogicalKeyboardKey.pageUp),
  ],
  ReaderShortcut.nextChapter: [
    KeyCombo(LogicalKeyboardKey.keyN),
    KeyCombo(LogicalKeyboardKey.pageDown),
  ],
  ReaderShortcut.toggleBars: [KeyCombo(LogicalKeyboardKey.keyM)],
  ReaderShortcut.fullScreen: [
    KeyCombo(LogicalKeyboardKey.keyF),
    KeyCombo(LogicalKeyboardKey.f11),
  ],
  ReaderShortcut.zoomIn: [
    KeyCombo(LogicalKeyboardKey.equal),
    KeyCombo(LogicalKeyboardKey.add),
    KeyCombo(LogicalKeyboardKey.numpadAdd),
  ],
  ReaderShortcut.zoomOut: [
    KeyCombo(LogicalKeyboardKey.minus),
    KeyCombo(LogicalKeyboardKey.numpadSubtract),
  ],
  ReaderShortcut.zoomReset: [
    KeyCombo(LogicalKeyboardKey.digit0),
    KeyCombo(LogicalKeyboardKey.numpad0),
  ],
  ReaderShortcut.leave: [
    KeyCombo(LogicalKeyboardKey.escape),
    KeyCombo(LogicalKeyboardKey.backspace),
  ],
  PlayerShortcut.playPause: [
    KeyCombo(LogicalKeyboardKey.space),
    KeyCombo(LogicalKeyboardKey.keyK),
  ],
  PlayerShortcut.seekBackShort: [KeyCombo(LogicalKeyboardKey.arrowLeft)],
  PlayerShortcut.seekForwardShort: [KeyCombo(LogicalKeyboardKey.arrowRight)],
  PlayerShortcut.seekBackLong: [KeyCombo(LogicalKeyboardKey.keyJ)],
  PlayerShortcut.seekForwardLong: [KeyCombo(LogicalKeyboardKey.keyL)],
  PlayerShortcut.skipIntro: [
    KeyCombo(LogicalKeyboardKey.keyS),
    KeyCombo(LogicalKeyboardKey.enter),
  ],
  PlayerShortcut.lineBack: [KeyCombo(LogicalKeyboardKey.keyA)],
  PlayerShortcut.lineAgain: [KeyCombo(LogicalKeyboardKey.keyR)],
  PlayerShortcut.lineNext: [KeyCombo(LogicalKeyboardKey.keyD)],
  PlayerShortcut.volumeUp: [KeyCombo(LogicalKeyboardKey.arrowUp)],
  PlayerShortcut.volumeDown: [KeyCombo(LogicalKeyboardKey.arrowDown)],
  PlayerShortcut.mute: [KeyCombo(LogicalKeyboardKey.keyM)],
  PlayerShortcut.previousEpisode: [KeyCombo(LogicalKeyboardKey.keyP)],
  PlayerShortcut.nextEpisode: [KeyCombo(LogicalKeyboardKey.keyN)],
  PlayerShortcut.fullScreen: [
    KeyCombo(LogicalKeyboardKey.keyF),
    KeyCombo(LogicalKeyboardKey.f11),
  ],
  PlayerShortcut.exitFullScreen: [KeyCombo(LogicalKeyboardKey.escape)],
};

List<String> keyLabels(Iterable<KeyCombo> keys) =>
    keys.map((k) => k.label).toSet().toList();

final fixedPlayerKeys = <KeyCombo, PlayerShortcut>{
  KeyCombo(LogicalKeyboardKey.comma): PlayerShortcut.previousFrame,
  KeyCombo(LogicalKeyboardKey.period): PlayerShortcut.nextFrame,
  KeyCombo(LogicalKeyboardKey.slash, shift: true): PlayerShortcut.showShortcuts,
  KeyCombo(LogicalKeyboardKey.f1): PlayerShortcut.showShortcuts,
  KeyCombo(LogicalKeyboardKey.digit0, control: true): PlayerShortcut.shadersOff,
  KeyCombo(LogicalKeyboardKey.digit1, control: true): PlayerShortcut.shaders,
  KeyCombo(LogicalKeyboardKey.digit2, control: true): PlayerShortcut.shaders,
  KeyCombo(LogicalKeyboardKey.digit3, control: true): PlayerShortcut.shaders,
  KeyCombo(LogicalKeyboardKey.digit4, control: true): PlayerShortcut.shaders,
  KeyCombo(LogicalKeyboardKey.digit5, control: true): PlayerShortcut.shaders,
  KeyCombo(LogicalKeyboardKey.digit6, control: true): PlayerShortcut.shaders,
};

Enum? shortcutFor(KeyBindings bindings, KeyCombo combo, {Enum? sameKindAs}) {
  if (sameKindAs is PlayerShortcut) {
    final fixed = fixedPlayerKeys[combo];
    if (fixed != null) return fixed;
  }
  for (final MapEntry(key: action, value: keys) in bindings.entries) {
    if (sameKindAs != null && action.runtimeType != sameKindAs.runtimeType) {
      continue;
    }
    if (keys.contains(combo)) return action;
  }
  return null;
}

String _id(Enum action) =>
    '${action is ReaderShortcut ? 'reader' : 'player'}.${action.name}';

KeyBindings resolveKeyBindings(List<String>? saved) {
  final byId = {
    for (final action in defaultKeyBindings.keys) _id(action): action,
  };
  final result = {...defaultKeyBindings};
  for (final entry in saved ?? const <String>[]) {
    if (entry.split('=') case [final id, final combos]) {
      final action = byId[id];
      final keys = combos.split(',').map(KeyCombo.decode).nonNulls.toList();
      if (action != null && keys.isNotEmpty) result[action] = keys;
    }
  }
  return result;
}

bool isDefaultBinding(Enum action, List<KeyCombo> keys) {
  final defaults = defaultKeyBindings[action]!;
  return keys.length == defaults.length && keys.every(defaults.contains);
}

List<String> encodeKeyBindings(KeyBindings bindings) => [
  for (final MapEntry(key: action, value: keys) in bindings.entries)
    if (!isDefaultBinding(action, keys))
      '${_id(action)}=${keys.map((k) => k.encode()).join(',')}',
];

@riverpod
class KeyBindingsState extends _$KeyBindingsState {
  @override
  KeyBindings build() {
    ref.watch(settingsRowProvider);
    return resolveKeyBindings(settingsRepository.current.keyboardShortcuts);
  }

  void set(Enum action, List<KeyCombo> keys) => _save({...state, action: keys});

  Enum? reset(Enum action) {
    final keys = defaultKeyBindings[action]!;
    final others = {...state}..remove(action);
    for (final key in keys) {
      final taken = shortcutFor(others, key, sameKindAs: action);
      if (taken != null) return taken;
    }
    set(action, keys);
    return null;
  }

  void resetAll() => _save({...defaultKeyBindings});

  void _save(KeyBindings bindings) {
    state = bindings;
    final saved = encodeKeyBindings(bindings);
    settingsRepository.update((s) => s.keyboardShortcuts = saved);
  }
}
