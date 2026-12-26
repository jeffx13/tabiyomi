import 'package:isar_community/isar.dart';
import 'package:mangayomi/utils/pinyin.dart';

part 'vocabulary_word.g.dart';

@collection
@Name('VocabularyWord')
class VocabularyWord {
  Id? id;

  @Index()
  int? clientId;

  String word;

  String? base;

  String lang;

  String? reading;

  String meaning;

  String? dictionary;

  String? note;

  String sentence;

  String bookTitle;

  String? source;
  String? link;
  String? chapterUrl;
  String? archivePath;
  String? cfi;

  int? due;

  double? stability;
  double? difficulty;
  int? reviewedAt;
  int? firstReviewedAt;
  int? reviews;
  int? lapses;

  int? scheduledAt;

  String? ankiSent;
  int? ankiNote;

  @Index()
  int createdAt;

  @Index()
  int? updatedAt;

  VocabularyWord({
    this.id = Isar.autoIncrement,
    this.clientId,
    required this.word,
    this.base,
    this.lang = '',
    this.reading,
    this.meaning = '',
    this.dictionary,
    this.note,
    this.sentence = '',
    this.bookTitle = '',
    this.source,
    this.link,
    this.chapterUrl,
    this.archivePath,
    this.cfi,
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  factory VocabularyWord.fromJson(Map<String, dynamic> json) => VocabularyWord(
    clientId: json['clientId'],
    word: json['word'] as String,
    base: json['base'],
    lang: json['lang'] ?? '',
    reading: json['reading'],
    meaning: json['meaning'] ?? '',
    dictionary: json['dictionary'],
    note: json['note'],
    sentence: json['sentence'] ?? '',
    bookTitle: json['bookTitle'] ?? '',
    source: json['source'],
    link: json['link'],
    chapterUrl: json['chapterUrl'],
    archivePath: json['archivePath'],
    cfi: json['cfi'],
    createdAt: json['createdAt'] ?? 0,
    updatedAt: json['updatedAt'] ?? 0,
  )..takeProgress(json, newer: true);

  Map<String, dynamic> toJson() => {
    'clientId': clientId,
    'word': word,
    'base': base,
    'lang': lang,
    'reading': reading,
    'meaning': meaning,
    'dictionary': dictionary,
    'note': note,
    'sentence': sentence,
    'bookTitle': bookTitle,
    'source': source,
    'link': link,
    'chapterUrl': chapterUrl,
    'archivePath': archivePath,
    'cfi': cfi,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    ...progress,
  };

  @ignore
  Map<String, dynamic> get progress => {
    'due': due,
    'stability': stability,
    'difficulty': difficulty,
    'reviewedAt': reviewedAt,
    'firstReviewedAt': firstReviewedAt,
    'reviews': reviews,
    'lapses': lapses,
    'scheduledAt': scheduledAt,
    'ankiSent': ankiSent,
    'ankiNote': ankiNote,
  };

  void setSchedule(Map<String, dynamic> json) {
    int? whole(String key) => (json[key] as num?)?.toInt();
    due = whole('due');
    stability = (json['stability'] as num?)?.toDouble();
    difficulty = (json['difficulty'] as num?)?.toDouble();
    reviewedAt = whole('reviewedAt');
    firstReviewedAt = whole('firstReviewedAt');
    reviews = whole('reviews');
    lapses = whole('lapses');
    scheduledAt = whole('scheduledAt');
  }

  bool takeProgress(Map<String, dynamic> json, {required bool newer}) {
    final before = '$progress';
    if (((json['scheduledAt'] as num?) ?? 0) > (scheduledAt ?? 0)) {
      setSchedule(json);
    }
    final sent = json['ankiSent'] as String?;
    if (sent != null && (newer || ankiSent == null)) ankiSent = sent;
    final note = (json['ankiNote'] as num?)?.toInt();
    if (note != null && (newer || ankiNote == null)) ankiNote = note;
    return '$progress' != before;
  }
}

bool vocabularyWordMatches(VocabularyWord w, String query) =>
    query.isEmpty ||
    isSpelledLike(w.word, query) ||
    isSpelledLike(w.base ?? '', query) ||
    [
      w.word,
      w.base,
      w.reading,
      w.meaning,
      w.note,
      w.sentence,
    ].any((field) => (field ?? '').toLowerCase().contains(query));
