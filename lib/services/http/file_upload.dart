import 'dart:async';
import 'dart:io';

import 'package:http/http.dart';

class FileUpload extends BaseRequest with Abortable {
  FileUpload(super.method, super.url, this.file, int length, {this.from = 0}) {
    contentLength = length - from;
  }

  final File file;
  final int from;
  final _stalled = Completer<void>();
  Timer? _timer;
  void Function()? _moved;

  @override
  Future<void> get abortTrigger => _stalled.future;

  @override
  ByteStream finalize() {
    super.finalize();
    return ByteStream(
      file.openRead(from).map((bytes) {
        _moved?.call();
        return bytes;
      }),
    );
  }

  Future<StreamedResponse> unlessStalled(
    Future<StreamedResponse> answer,
    Duration limit,
  ) async {
    _moved = () {
      _timer?.cancel();
      _timer = Timer(limit, _stalled.complete);
    };
    _moved!();
    try {
      return await answer;
    } on RequestAbortedException {
      throw TimeoutException('No answer to an upload', limit);
    } finally {
      _moved = null;
      _timer!.cancel();
    }
  }
}
