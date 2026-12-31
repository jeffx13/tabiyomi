import 'package:mangayomi/models/chapter_lock.dart';

class MChapter {
  String? name;

  String? url;

  String? dateUpload;

  String? scanlator;

  bool? isFiller;

  String? thumbnailUrl;

  String? description;

  String? downloadSize;

  String? duration;

  double? number;

  bool? extra;

  ChapterLock? locked;

  MChapter({
    this.name,
    this.url,
    this.dateUpload,
    this.scanlator,
    this.isFiller = false,
    this.thumbnailUrl,
    this.description,
    this.downloadSize,
    this.duration,
    this.number,
    this.extra = false,
    this.locked,
  });
  factory MChapter.fromJson(Map<String, dynamic> json) {
    return MChapter(
      name: json['name']?.toString(),
      url: json['url']?.toString(),
      dateUpload: json['dateUpload']?.toString(),
      scanlator: json['scanlator']?.toString(),
      isFiller: json['isFiller'] ?? false,
      thumbnailUrl: json['thumbnailUrl']?.toString(),
      description: json['description']?.toString(),
      downloadSize: json['downloadSize']?.toString(),
      duration: json['duration']?.toString(),
      number: (json['number'] as num?)?.toDouble(),
      extra: json['extra'] == true,
      locked: ChapterLock.of(json['locked']),
    );
  }
  Map<String, dynamic> toJson() => {
    'name': name,
    'url': url,
    'dateUpload': dateUpload,
    'scanlator': scanlator,
    'isFiller': isFiller,
    'thumbnailUrl': thumbnailUrl,
    'description': description,
    'downloadSize': downloadSize,
    'duration': duration,
    'number': number,
    'extra': extra,
    'locked': locked?.name,
  };
}
