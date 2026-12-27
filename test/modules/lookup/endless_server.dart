import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

class EndlessServer {
  EndlessServer._(this._server);

  static Future<EndlessServer> start(String said) async {
    final endless = EndlessServer._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    );
    addTearDown(endless._server.close);
    endless._server.listen((socket) => endless._answer(socket, said));
    return endless;
  }

  final ServerSocket _server;
  final gone = <Future<void>>[];

  int get port => _server.port;

  void _answer(Socket socket, String said) {
    final closed = Completer<void>();
    gone.add(closed.future.timeout(const Duration(seconds: 10)));
    void done([Object? _]) {
      if (!closed.isCompleted) closed.complete();
      socket.destroy();
    }

    socket.done.ignore();
    var sent = false;
    socket.listen(
      (_) {
        if (sent) return;
        sent = true;
        socket.write(
          'HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\n'
          'connection: close\r\n\r\n$said',
        );
      },
      onDone: done,
      onError: done,
    );
  }
}
