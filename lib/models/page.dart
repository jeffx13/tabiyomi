import 'package:mangayomi/eval/http_response_extensions.dart';

class PageUrl {
  String url;
  String? fileName;
  Map<String, String>? headers;

  Map<String, String>? forSource;

  PageUrl(this.url, {this.fileName, this.headers, this.forSource});
  factory PageUrl.fromJson(Map<String, dynamic> json) {
    return PageUrl(
      json['url']?.toString().trim() ?? '',
      headers: (json['headers'] as Map?)?.toMapStringString,
      forSource: (json['forSource'] as Map?)?.toMapStringString,
    );
  }
  Map<String, dynamic> toJson() => {
    'url': url,
    'headers': ?headers,
    'fileName': ?fileName,
    'forSource': ?forSource,
  };

  @override
  String toString() {
    return 'PageUrl(url: $url, headers: $headers, fileName: $fileName)';
  }
}
