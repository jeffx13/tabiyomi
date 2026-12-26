import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:mangayomi/services/http/m_client.dart';

void answerWeb(MockClientHandler handler) => standInForWeb(MockClient(handler));

void standInForWeb(Client client) {
  final before = MClient.standIn;
  MClient.standIn = client;
  addTearDown(() => MClient.standIn = before);
}
