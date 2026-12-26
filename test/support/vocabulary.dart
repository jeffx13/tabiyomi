import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';

class FakeWords extends VocabularyRepository {
  FakeWords(this.words);
  final List<VocabularyWord> words;
  final deleted = <VocabularyWord>[];

  @override
  List<VocabularyWord> getAll() => words;
  @override
  VocabularyWord? byId(int id) => words.firstWhereOrNull((w) => w.id == id);
  @override
  VocabularyWord? find(String _, String _) => words.firstOrNull;
  @override
  Future<void> save(VocabularyWord word) async {}
  @override
  Future<void> delete(List<VocabularyWord> words) async =>
      deleted.addAll(words);
}

void useWords(FakeWords words) {
  final before = vocabularyRepository;
  vocabularyRepository = words;
  addTearDown(() => vocabularyRepository = before);
}
