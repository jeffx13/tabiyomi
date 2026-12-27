import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/novel_reader/novel_pages.dart';
import 'package:mangayomi/modules/novel_reader/novel_place.dart';
import 'package:mangayomi/modules/reader_common/novel_reader_controller_provider.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_progress_slider.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_text_look.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

class _Controller extends Fake implements NovelReaderController {
  final saved = <double>[];

  @override
  void setChapterOffset(
    double newOffset,
    double maxOffset,
    bool save, {
    Chapter? of,
  }) => saved.add(newOffset / maxOffset);
}

final _html = '<p>The lantern swung above the door all night.</p>' * 80;

const NovelTextLook _look = (
  fontSize: 14,
  lineHeight: 1.5,
  padding: 16,
  fontFamily: null,
  removeExtraSpacing: false,
  textAlign: TextAlign.left,
  textColor: Colors.black,
  backgroundColor: Colors.white,
);

void main() {
  late NovelPlace place;
  late NovelPages pages;

  setUp(() {
    place = NovelPlace(
      _Controller(),
      Chapter(mangaId: 1, name: 'One'),
      openAt: 0,
    );
    pages = NovelPages(place);
  });
  tearDown(() {
    pages.dispose();
    place.dispose();
  });

  final cut = Expanded(
    child: LayoutBuilder(
      builder: (context, constraints) {
        pages.layout(context, _html, constraints.biggest, _look);
        return const SizedBox();
      },
    ),
  );

  test('a section pulled back into counts as read only once it was', () {
    final controller = _Controller();
    final place = NovelPlace(
      controller,
      Chapter(mangaId: 1, name: 'One'),
      openAt: 1,
    );
    addTearDown(place.dispose);
    place.turned(1, scrubbing: false);
    expect(controller.saved, isEmpty);
    for (final at in [.5, 1.0]) {
      place.turned(at, scrubbing: false);
    }
    expect(controller.saved, [.5, 1.0]);
  });

  testWidgets('the slider hears of pages cut after it was built', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Column(
            children: [
              NovelProgressSlider(
                place: place,
                pages: pages,
                paged: true,
                isDouble: false,
              ),
              cut,
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final count = pages.pagination!.pageCount;
    expect(count, greaterThan(1));
    expect(find.text('$count'), findsOneWidget);
  });

  testWidgets('a turned phone stays where it was scrolled to', (tester) async {
    void show(PageMode pageMode, ReaderMode readerMode) => pages.sync(
      pageMode: pageMode,
      readerMode: readerMode,
      autoScroll: ValueNotifier(false),
      stopAutoScroll: () {},
      startAutoScroll: () {},
    );
    await tester.pumpWidget(testApp(Column(children: [cut])));
    show(PageMode.onePage, ReaderMode.ltr);
    await tester.pumpWidget(
      testApp(
        SingleChildScrollView(
          controller: place.scrollController,
          child: const SizedBox(height: 5000),
        ),
      ),
    );
    show(PageMode.onePage, ReaderMode.verticalContinuous);
    await tester.pumpAndSettle();
    place.scrollController.jumpTo(2000);

    show(PageMode.doublePage, ReaderMode.verticalContinuous);
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(place.scrollController.offset, 2000);
    await tester.pumpWidget(const SizedBox());
  });
}
