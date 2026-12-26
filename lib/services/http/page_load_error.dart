import 'package:http/http.dart';
import 'package:mangayomi/services/download_manager/download_retry.dart';
import 'package:mangayomi/services/http/source_answers.dart';

enum PageFailure { noConnection, busy, notFound, other }

class PageLoadError implements Exception {
  const PageLoadError(
    this.reason, {
    this.status,
    this.retryAfter,
    this.cause,
    this.check,
  });

  factory PageLoadError.response(BaseResponse response) {
    final status = response.statusCode;
    final check = isSiteCheck(response);
    return PageLoadError(
      switch (status) {
        _ when check => PageFailure.other,
        401 || 403 || 404 || 410 => PageFailure.notFound,
        408 || 429 || >= 500 => PageFailure.busy,
        _ => PageFailure.other,
      },
      status: status,
      retryAfter: parseRetryAfter(response.headers['retry-after']),
      check: check ? '${response.request?.url}' : null,
    );
  }

  static PageLoadError from(Object error) => error is PageLoadError
      ? error
      : PageLoadError(PageFailure.other, cause: error);

  final PageFailure reason;
  final int? status;
  final Duration? retryAfter;
  final Object? cause;

  final String? check;

  bool get retryable =>
      reason == PageFailure.noConnection || reason == PageFailure.busy;

  bool get linkDead => reason == PageFailure.notFound;

  @override
  String toString() =>
      'PageLoadError: ${reason.name}'
      '${status == null ? '' : ', status $status'}'
      '${cause == null ? '' : '. Cause: $cause'}';
}
