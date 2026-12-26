class PairedDevice {
  const PairedDevice({
    required this.fingerprint,
    required this.name,
    required this.pairedAt,
    this.lastSyncAt,
  });

  factory PairedDevice.fromJson(Map<String, dynamic> json) => PairedDevice(
    fingerprint: json['fingerprint'] as String,
    name: json['name'] as String,
    pairedAt: json['pairedAt'] as int,
    lastSyncAt: json['lastSyncAt'] as int?,
  );

  final String fingerprint;

  final String name;
  final int pairedAt;

  final int? lastSyncAt;

  Map<String, dynamic> toJson() => {
    'fingerprint': fingerprint,
    'name': name,
    'pairedAt': pairedAt,
    if (lastSyncAt != null) 'lastSyncAt': lastSyncAt,
  };
}

const syncHostNameKey = 'hostName';

const maxDeviceNameBytes = 200;

String? fitDeviceName(String name) {
  final runes = name.trim().runes.toList();
  final fitted = StringBuffer();
  var bytes = 0;
  for (final rune in runes) {
    final size = rune < 0x80
        ? 1
        : (rune < 0x800 ? 2 : (rune < 0x10000 ? 3 : 4));
    if (bytes + size > maxDeviceNameBytes) break;
    bytes += size;
    fitted.writeCharCode(rune);
  }
  final result = fitted.toString().trim();
  return result.isEmpty ? null : result;
}
