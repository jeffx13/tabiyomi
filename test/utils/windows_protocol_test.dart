import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/url_protocol/windows_protocol.dart';

void main() {
  test('the command quotes the executable and the link', () {
    expect(
      protocolCommand(r'C:\Program Files\Tabiyomi\app.exe'),
      r'"C:\Program Files\Tabiyomi\app.exe" "%1"',
    );
  });

  test("a scheme is taken only when it is nobody else's", () {
    bool free(String? command, {bool there = true}) =>
        schemeIsFree(command, r'D:\Apps\tabiyomi.exe', exists: (_) => there);
    expect(free(null), isTrue);
    expect(free('"C:\\Old\\Tabiyomi.exe" "%1"'), isTrue);
    expect(free(r'"C:\Apps\mangayomi.exe" "%1"'), isFalse);
    expect(free(r'"C:\Apps\mangayomi.exe" "%1"', there: false), isTrue);
    expect(free(r'C:\Program Files\other.exe %1', there: false), isFalse);
  });
}
