/// flutter_qjs doesn't throw: check JsEvalResult.isError
library;

bool isNotImplementedError(String message) =>
    message.contains('not implemented');

class ExtensionError implements Exception {
  ExtensionError({
    required this.sourceName,
    required this.whileDoing,
    required String reported,
  }) : reported = reported.trim();

  final String sourceName;
  final String whileDoing;
  final String reported;

  String get said => reported.replaceFirst(RegExp('^Error: '), '');

  @override
  String toString() =>
      'Extension "$sourceName" failed while $whileDoing'
      '${reported.isEmpty ? '' : ': $reported'}';
}
