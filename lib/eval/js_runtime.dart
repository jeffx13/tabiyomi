import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:mangayomi/eval/source_deadline.dart';

/// iPhone threads have 1 MB: a bigger JS stack crashes on endless recursion
JavascriptRuntime newJsRuntime() => QuickJsRuntime2(
  stackSize: 1024 * 1024,
  timeout: 20000,
  memoryLimit: 512 * 1024 * 1024,
)..enableHandlePromises();

Future<JsEvalResult> callSource(
  JavascriptRuntime runtime,
  String code, {
  required Duration quiet,
  required void Function(JsEvalResult evaluated) check,
}) => untilQuiet(quiet, (silence) async {
  final evaluated = await runtime.evaluateAsync(code);
  check(evaluated);
  final promised = evaluated.rawResult;
  // handlePromise runs JS jobs only until its argument completes
  return runtime.handlePromise(
    promised is Future
        ? JsEvalResult(evaluated.stringResult, Future.any([promised, silence]))
        : evaluated,
  );
});
