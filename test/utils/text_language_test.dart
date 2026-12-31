import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/text_language.dart';

void main() {
  test("a synopsis's language is told by its script or its words", () {
    expect(languageOfText('一个普通山村小子的修仙之路。'), 'zh');
    expect(languageOfText('少年は旅に出る。'), 'ja');
    expect(languageOfText('평범한 소년의 이야기입니다'), 'ko');
    expect(
      languageOfText('The story of a boy who leaves the village with his dog.'),
      'en',
    );
    expect(
      languageOfText('El viaje de un niño por las montañas con su perro'),
      'es',
    );
    expect(languageOfText('একটি ছেলের গল্প, যে গ্রাম ছেড়ে যায়।'), 'bn');
    expect(languageOfText('এজন ল’ৰাৰ কাহিনী, যি গাঁও এৰি যায়।'), 'as');
    expect(languageOfText('Naruto Shippuden'), isNull);
  });
}
