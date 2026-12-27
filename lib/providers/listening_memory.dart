import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef HeardPlace = ({int chapterId, Map<String, dynamic> place});

typedef ListeningMemory = ({HeardPlace? last, HeardPlace? slept});

({HeardPlace heard, bool play})? pendingReadAloud;

final listeningMemoryProvider =
    NotifierProvider<ListeningMemoryNotifier, ListeningMemory>(
      ListeningMemoryNotifier.new,
    );

class ListeningMemoryNotifier extends Notifier<ListeningMemory> {
  late final Future<File?> _file = _read();

  /// Values set before the file is read must not be overwritten
  final _set = <String>{};

  @override
  ListeningMemory build() {
    unawaited(_file);
    return (last: null, slept: null);
  }

  Future<File?> _read() async {
    File? file;
    try {
      final support = await getApplicationSupportDirectory();
      file = File(p.join(support.path, 'read_aloud.json'));
      if (file.existsSync()) {
        final json = jsonDecode(file.readAsStringSync()) as Map;
        state = (
          last: _set.contains('last') ? state.last : _placeIn(json['last']),
          slept: _set.contains('slept') ? state.slept : _placeIn(json['slept']),
        );
      }
    } catch (error) {
      AppLogger.log('read aloud: $error', logLevel: LogLevel.warning);
    }
    return file;
  }

  static HeardPlace? _placeIn(Object? json) => switch (json) {
    {'chapter': final int id, 'place': final Map place} => (
      chapterId: id,
      place: place.cast<String, dynamic>(),
    ),
    _ => null,
  };

  static Map<String, dynamic>? _json(HeardPlace? at) =>
      at == null ? null : {'chapter': at.chapterId, 'place': at.place};

  void keepLast(HeardPlace? last) {
    _set.add('last');
    if (!_same(state.last, last)) _keep((last: last, slept: state.slept));
  }

  void forget(int chapterId) {
    if (ref.mounted && state.last?.chapterId == chapterId) keepLast(null);
  }

  void forgetBook() {
    if (state.last?.place.isEmpty ?? false) keepLast(null);
  }

  void keepSlept(HeardPlace? slept) {
    _set.add('slept');
    if (!_same(state.slept, slept)) _keep((last: state.last, slept: slept));
  }

  static bool _same(HeardPlace? a, HeardPlace? b) =>
      a?.chapterId == b?.chapterId && mapEquals(a?.place, b?.place);

  void _keep(ListeningMemory next) {
    state = next;
    unawaited(
      _file.then((file) {
        if (file == null) return;
        try {
          File('${file.path}.tmp')
            ..writeAsStringSync(
              jsonEncode({
                'last': _json(state.last),
                'slept': _json(state.slept),
              }),
            )
            ..renameSync(file.path);
        } catch (error) {
          AppLogger.log('read aloud: $error', logLevel: LogLevel.warning);
        }
      }),
    );
  }
}
