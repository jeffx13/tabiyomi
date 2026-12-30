import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/js_errors.dart';
import 'package:mangayomi/services/source_failure.dart';

void main() {
  group('telling an unimplemented method from a broken source', () {
    test('the base class saying so is not a failure', () {
      expect(
        isNotImplementedError('Error: getFilterList not implemented'),
        true,
      );
      expect(
        isNotImplementedError('Error: getVideoList not implemented'),
        true,
      );
    });

    test('anything else is', () {
      expect(
        isNotImplementedError("ReferenceError: 'extention' is not defined"),
        false,
      );
      expect(
        isNotImplementedError('TypeError: x.toList is not a function'),
        false,
      );
      expect(isNotImplementedError('SyntaxError: unexpected token'), false);
    });
  });

  group('what the reader is told', () {
    test('names the source, what it was doing, and what it said', () {
      final message =
          '${ExtensionError(sourceName: 'AnimeWorld', whileDoing: 'loading the source', reported: "ReferenceError: 'extention' is not defined")}';

      expect(message, contains('AnimeWorld'));
      expect(message, contains('loading the source'));
      expect(message, contains('extention'));
    });

    test('still says something when the source said nothing', () {
      final message =
          '${ExtensionError(sourceName: 'AnimeWorld', whileDoing: 'loading the source', reported: '   ')}';

      expect(message, contains('AnimeWorld'));
      expect(message, isNot(endsWith(': ')));
    });

    test('what its author wrote stands alone where that is all one needs', () {
      String told(String reported) => failureInWords(
        SourceFailure(
          ExtensionError(
            sourceName: '起点中文网',
            whileDoing: 'loading content',
            reported: reported,
          ),
          SourceProblem.extension,
        ),
      );

      expect(told('Error: 这是起点的付费章节'), '这是起点的付费章节');
      expect(told('TypeError: x is null'), 'TypeError: x is null');
      expect(told(''), contains('loading content'));
    });
  });
}
