import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/services/discovery/bangumi.dart';

void main() {
  test(
    'the seasons before and after are followed, all on one client',
    () async {
      const linked = {
        1: [(2, '续集'), (9, '书籍')],
        2: [(1, '前传'), (3, '续集')],
        3: [(2, '前传')],
      };
      var clients = 0;
      final chain = await http.runWithClient(() => bangumiSeasonChain(2), () {
        clients++;
        return MockClient((request) async {
          final [_, _, id, ...rest] = request.url.pathSegments;
          final answer = rest.isEmpty
              ? {'name': 'S$id', 'eps': 12, 'date': '202$id-04-01'}
              : [
                  for (final (other, relation) in linked[int.parse(id)]!)
                    {'id': other, 'type': bangumiAnime, 'relation': relation},
                ];
          return http.Response.bytes(utf8.encode(jsonEncode(answer)), 200);
        });
      });
      expect(
        {for (final entry in chain) entry.id: entry.name},
        {1: 'S1', 2: 'S2', 3: 'S3'},
      );
      expect(clients, 1);
    },
  );
}
