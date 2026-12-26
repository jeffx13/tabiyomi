import 'dart:typed_data';

class TsInfo {
  final String name;
  final String url;

  final ({int start, int length})? range;

  final int sequence;

  final ({String url, Uint8List? iv})? encryption;

  Uint8List? key;

  TsInfo(
    this.name,
    this.url, {
    this.range,
    this.sequence = 0,
    this.encryption,
    this.key,
  });

  @override
  String toString() => 'TsInfo(name: $name, url: $url)';
}
