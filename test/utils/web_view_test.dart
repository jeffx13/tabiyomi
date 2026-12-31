import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/web_view.dart';

void main() {
  test(
    'a page is answered while it is there, and never once it is gone',
    () async {
      expect(await answerWhile(() => true, Future.value(1)), 1);
      var open = true, answered = false;
      final answer = Completer<int>();
      unawaited(
        answerWhile(() => open, answer.future).then((_) => answered = true),
      );
      open = false;
      answer.complete(2);
      await pumpEventQueue();
      expect(answered, isFalse);
    },
  );
}
