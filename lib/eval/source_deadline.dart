import 'dart:async';

const _answered = #sourceAnswered;

void sourceAnswered() => (Zone.current[_answered] as void Function()?)?.call();

T hearingAnswers<T>(void Function() onAnswer, T Function() work) {
  final outer = Zone.current[_answered] as void Function()?;
  return runZoned(
    work,
    zoneValues: {
      _answered: () {
        outer?.call();
        onAnswer();
      },
    },
  );
}

Future<T> untilQuiet<T>(
  Duration quiet,
  Future<T> Function(Future<Never> silence) work, {
  String? message,
}) {
  final silence = Completer<Never>();
  Timer start() => Timer(
    quiet,
    () => silence.completeError(TimeoutException(message, quiet)),
  );
  var timer = start();
  var over = false;
  return hearingAnswers(
    () {
      if (over || silence.isCompleted) return;
      timer.cancel();
      timer = start();
    },
    () => Future.any([Future.sync(() => work(silence.future)), silence.future]),
  ).whenComplete(() {
    over = true;
    timer.cancel();
  });
}
