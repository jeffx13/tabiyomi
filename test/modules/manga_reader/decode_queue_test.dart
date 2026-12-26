import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/src/ffi_image_decoder.dart';

void main() {
  test('the highest priority goes first', () {
    expect(highestPriorityIndex([1, 4, 1000, 2]), 2);
  });

  test('equal priorities go in the order they were queued', () {
    expect(highestPriorityIndex([2, 8, 8, 1]), 1);
  });

  test('a lone job goes', () {
    expect(highestPriorityIndex([1]), 0);
  });
}
