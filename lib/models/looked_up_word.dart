import 'package:isar_community/isar.dart';

part 'looked_up_word.g.dart';

@collection
@Name('LookedUpWord')
class LookedUpWord {
  Id? id;

  @Index(caseSensitive: false)
  String word;

  String lang;

  String meaning;

  @Index()
  int at;

  LookedUpWord({
    this.id = Isar.autoIncrement,
    required this.word,
    this.lang = '',
    this.meaning = '',
    this.at = 0,
  });
}
