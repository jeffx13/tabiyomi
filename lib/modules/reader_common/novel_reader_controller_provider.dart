import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/reader_common/chapter_finished.dart';
import 'package:mangayomi/modules/reader_common/novel_progress.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_reader_settings_mixin.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'novel_reader_controller_provider.g.dart';

@riverpod
class NovelReaderController extends _$NovelReaderController
    with ChapterControllerMixin, ChapterReaderSettingsMixin {
  @override
  void build({required Chapter chapter}) {
    _sessionChapter = chapterRepository.resolveForReading(chapter);
    ref.onDispose(chapterRepository.retainForReading(this.chapter));
  }

  Chapter? _sessionChapter;
  bool _finished = false;
  @override
  Chapter get chapter => _sessionChapter ?? super.chapter;

  @override
  final bool incognitoMode = settingsRepository.current.incognitoMode!;

  ReaderMode getReaderMode() {
    final personalReaderModeList =
        getIsarSetting().personalReaderModeList ?? [];
    final personalReaderMode = personalReaderModeList.where(
      (element) => element.mangaId == getManga().id,
    );
    if (personalReaderMode.isNotEmpty) {
      return personalReaderMode.first.readerMode;
    }
    return settingsRepository.current.novelPagedByDefault == true
        ? ReaderMode.ltr
        : ReaderMode.verticalContinuous;
  }

  void setReaderMode(ReaderMode newReaderMode) {
    List<PersonalReaderMode>? personalReaderModeLists = [];
    for (var personalReaderMode
        in getIsarSetting().personalReaderModeList ?? []) {
      if (personalReaderMode.mangaId != getManga().id) {
        personalReaderModeLists.add(personalReaderMode);
      }
    }
    personalReaderModeLists.add(
      PersonalReaderMode()
        ..mangaId = getManga().id
        ..readerMode = newReaderMode,
    );
    settingsRepository.update(
      (s) => s.personalReaderModeList = personalReaderModeLists,
    );
    onSettingsMutated();
  }

  void setChapterOffset(
    double newOffset,
    double maxOffset,
    bool save, {
    Chapter? of,
  }) {
    if (incognitoMode || (of == null && _finished)) return;
    final finished = readToEnd(newOffset, maxOffset);
    if (!finished && !save) return;
    final ch = of ?? chapter;
    if (!finished) {
      final place = savedPosition(newOffset, maxOffset);
      // Re-dating the same place beats another device's progress
      if (ch.lastPageRead == place) return;
      ch.lastPageRead = place;
      writeChapter(ch, (stored) => stored.lastPageRead = place);
      return;
    }
    if (of == null) _finished = true;
    finishChapter(ref, ch, web: (ch.archivePath ?? '').isEmpty);
  }
}
