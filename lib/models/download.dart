import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';

part 'download.g.dart';

@collection
@Name("Download")
class Download {
  Id? id;

  int? succeeded;

  int? failed;

  int? total;

  @Index()
  bool? isDownload;

  bool? isStartDownload;

  bool? byItself;

  bool? namedById;

  String? error;

  bool? paused;

  int? tries;

  int? retryAt;

  bool? subtitlesMissing;
  bool? commentsMissing;

  final chapter = IsarLink<Chapter>();

  Download({
    this.id = 0,
    required this.succeeded,
    required this.failed,
    required this.total,
    required this.isDownload,
    required this.isStartDownload,
  });
  Download.fromJson(Map<String, dynamic> json) {
    failed = json['failed'];
    id = json['id'];
    isDownload = json['isDownload'];
    isStartDownload = json['isStartDownload'];
    namedById = json['namedById'];
    subtitlesMissing = json['subtitlesMissing'];
    commentsMissing = json['commentsMissing'];
    byItself = json['byItself'];
    paused = json['paused'];
    tries = json['tries'];
    retryAt = json['retryAt'];
    succeeded = json['succeeded'];
    total = json['total'];
  }

  Map<String, dynamic> toJson() => {
    'failed': failed,
    'id': id,
    'isDownload': isDownload,
    'isStartDownload': isStartDownload,
    'namedById': namedById,
    'subtitlesMissing': subtitlesMissing,
    'commentsMissing': commentsMissing,
    'byItself': byItself,
    'paused': paused,
    'tries': tries,
    'retryAt': retryAt,
    'succeeded': succeeded,
    'total': total,
  };
}
