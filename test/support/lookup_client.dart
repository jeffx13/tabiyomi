import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/modules/lookup/lookup_http.dart';

void useLookupClient(
  FutureOr<http.Response> Function(http.Request request) answer,
) {
  late http.Client before;
  setUpAll(() {
    before = lookupClient;
    lookupClient = MockClient((request) async => answer(request));
  });
  tearDownAll(() => lookupClient = before);
}
