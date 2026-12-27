import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/player/widgets/player_title.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

Future<void> _pump(
  WidgetTester tester,
  String words, {
  required double width,
  TextDirection direction = TextDirection.ltr,
}) => tester.pumpWidget(
  testApp(
    Material(
      child: Directionality(
        textDirection: direction,
        child: Center(
          child: SizedBox(
            width: width,
            child: PlayerTitle(
              onTap: () {},
              child: Text(
                words,
                maxLines: 2,
                style: const TextStyle(fontSize: 20),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('the arrow follows the last word of a title in two lines, from '
      'either side', (tester) async {
    for (final (direction, words) in const [
      (TextDirection.ltr, 'aaaaa bbb'),
      (TextDirection.rtl, 'ששששש בבב'),
    ]) {
      for (final width in const [200.0, 130.0]) {
        await _pump(tester, words, width: width, direction: direction);
        final line = tester.renderObject<RenderParagraph>(
          find.textContaining(words, findRichText: true),
        );
        final last = line.getBoxesForSelection(
          const TextSelection(baseOffset: 6, extentOffset: 9),
        );
        final word = last.last.toRect().shift(line.localToGlobal(Offset.zero));
        final arrow = tester.getRect(find.byType(Icon));
        expect(arrow.center.dy, closeTo(word.center.dy, 6), reason: '$width');
        expect(
          direction == TextDirection.ltr
              ? arrow.left - word.right
              : word.left - arrow.right,
          inInclusiveRange(-1, 8),
          reason: '$direction $width',
        );
      }
    }
  });

  testWidgets('the arrow stands beside words that leave it no room', (
    tester,
  ) async {
    await _pump(tester, 'aaaaa', width: 110);
    final words = tester.getRect(find.text('aaaaa'));
    final arrow = tester.getRect(find.byType(Icon));
    expect(arrow.left, greaterThanOrEqualTo(words.right));
    expect(arrow.center.dy, closeTo(words.center.dy, 1));
  });
}
