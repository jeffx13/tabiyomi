import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/book_reader/story/story_text.dart';

const _chapters = <StoryChapter>[
  (f: 0, name: 'Prologue'),
  (f: 0.25, name: 'Chapter 1'),
  (f: 0.5, name: 'Chapter 2'),
];

void main() {
  test('text is cut where the chapters of one long section begin', () {
    final parts = storyParts(
      const [
        (section: 0, text: 'one.two.', length: 8),
        (section: 1, text: 'thr', length: 8),
      ],
      const [0, 0.5],
      _chapters,
    );
    expect(parts, [
      (chapter: 'Prologue', text: 'one.'),
      (chapter: 'Chapter 1', text: 'two.'),
      (chapter: 'Chapter 2', text: 'thr'),
    ]);
  });

  test('what came after a summary keeps its chapters\' names', () {
    final parts = partsSince(
      const [
        (section: 0, text: 'one.two.', length: 8),
        (section: 1, text: 'thr', length: 8),
      ],
      (section: 0, offset: 6, text: 'So far.'),
      const [0, 0.5],
      _chapters,
    );
    expect(parts, [
      (chapter: 'Chapter 1', text: 'o.'),
      (chapter: 'Chapter 2', text: 'thr'),
    ]);
  });

  test('passages are the sentences around a name', () {
    final found = passagesOf(const [
      (
        chapter: '1',
        text: 'It rained. We waited. Then Ann came. She sat. Dusk fell. Annie left.',
      ),
      (chapter: '2', text: 'Nobody here.'),
      (chapter: '3', text: '他走了。韩立笑了。风很大。天黑了。'),
    ], 'Ann');
    expect(found, [
      (chapter: '1', text: 'We waited. Then Ann came. She sat. '),
    ]);
    expect(
      passagesOf(const [(chapter: '3', text: '甲。他走了。韩立笑了。风很大。天黑了。')], '韩立'),
      [(chapter: '3', text: '他走了。韩立笑了。风很大。')],
    );
  });

  test('the first, the latest and some between are picked, in order', () {
    final all = [
      for (var i = 0; i < 100; i++) (chapter: '${i + 1}', text: 'x' * 20),
    ];
    final picked = [
      for (final p in pickPassages(all, 150)) int.parse(p.chapter!),
    ];
    expect(picked.length, 15);
    expect(picked, containsAll([1, 2, 3, 97, 98, 99, 100, 51]));
    expect([...picked]..sort(), picked);
  });

  test('a long story goes in parts, its latest chapter whole', () {
    final all = [
      for (var i = 0; i < 50; i++)
        (chapter: '${i + 1}', text: '$i ${'word ' * 200}'),
    ];
    final sent = soFar(all, 4000);
    expect(sent.last, all.last);
    expect(sent.first.chapter, '1');
    expect(sent.first.text.length, lessThan(all.first.text.length));
    expect(soFar(all.sublist(0, 2), 4000), all.sublist(0, 2));
  });
}
