part of 'storage_sync.dart';

const _stateRow = 'storage';
const _queued = 'storage:queued';

class _Device {
  _Device({this.name = '', this.high = 0, Set<int>? broken})
    : broken = broken ?? {};

  factory _Device.fromJson(Map<String, dynamic> json) => _Device(
    name: json['name'] as String,
    high: json['high'] as int,
    broken: {...(json['broken'] as List).cast<int>()},
  );

  String name;

  int high;

  final Set<int> broken;

  Map<String, dynamic> toJson() => {
    'name': name,
    'high': high,
    'broken': [...broken],
  };
}

class _State {
  _State();

  factory _State.from(String? data) {
    final state = _State();
    if (data == null) return state;
    final json = jsonDecode(data) as Map<String, dynamic>;
    state
      ..next = json['next'] as int
      ..uploaded = json['uploaded'] as int
      ..packSize = json['packSize'] as int
      ..floor = json['floor'] as int;
    for (final MapEntry(:key, :value) in (json['devices'] as Map).entries) {
      state.devices[key as String] = _Device.fromJson(
        value as Map<String, dynamic>,
      );
    }
    for (final entry in json['log'] as List) {
      final [String device, int number, int stamp] = entry as List;
      state.log.add((device, number, stamp));
    }
    state.reported.addAll((json['reported'] as List).cast<String>());
    return state;
  }

  var next = 1;

  var uploaded = 0;
  var packSize = 0;

  final devices = <String, _Device>{};

  final log = <(String, int, int)>[];

  var floor = 0;

  final reported = <String>{};

  static const _logLength = 300;

  _Device device(String id) => devices[id] ??= _Device();

  int high(String id) => devices[id]?.high ?? 0;

  void note(String device, int number, int stamp) {
    log.add((device, number, stamp));
    if (log.length > _logLength) floor = log.removeAt(0).$3;
  }

  int seenBy(String writer, Map<String, int> seen) {
    var until = floor;
    for (final (device, number, stamp) in log) {
      if (device != writer && (seen[device] ?? 0) < number) break;
      until = stamp;
    }
    return until;
  }

  Map<String, List<_File>> pending(List<_File> files) {
    final byDevice = <String, List<_File>>{};
    for (final file in files) {
      if (!file.partial) (byDevice[file.device] ??= []).add(file);
    }
    return {
      for (final MapEntry(key: id, value: all) in byDevice.entries)
        id: _pendingOf(id, all..sort((a, b) => a.number - b.number)),
    };
  }

  List<_File> _pendingOf(String id, List<_File> all) {
    final known = device(id);
    if (all.isNotEmpty && all.last.number < known.high) known.high = 0;
    known.broken.removeWhere((n) => !all.any((file) => file.number == n));
    final last = all.where((file) => file.all).lastOrNull;
    final pack = last?.number;
    if (pack != null &&
        last!.routine &&
        pack > known.high &&
        known.high > 0 &&
        known.high >= pack - 1 &&
        known.broken.isEmpty) {
      known.high = pack;
    }
    return [
      for (final file in all)
        if ((pack == null || file.number >= pack) &&
            (file.number > known.high || known.broken.contains(file.number)))
          file,
    ];
  }

  Map<String, dynamic> toJson() => {
    'next': next,
    'uploaded': uploaded,
    'packSize': packSize,
    'floor': floor,
    'devices': {
      for (final MapEntry(:key, :value) in devices.entries) key: value.toJson(),
    },
    'log': [
      for (final (device, number, stamp) in log) [device, number, stamp],
    ],
    'reported': [...reported],
  };
}
