import 'dart:io';

const _signIns = {HttpHeaders.cookieHeader, HttpHeaders.authorizationHeader};

const _transport = {
  HttpHeaders.acceptEncodingHeader,
  HttpHeaders.connectionHeader,
  HttpHeaders.contentLengthHeader,
  HttpHeaders.hostHeader,
  HttpHeaders.transferEncodingHeader,
  'keep-alive',
};

/// Sign-in headers only go to the video's own site
Map<String, String> partHeaders(
  Map<String, String> headers,
  Uri part, {
  required Uri video,
}) {
  final home = part.host == video.host || part.host.endsWith('.${video.host}');
  return {
    for (final MapEntry(:key, :value) in headers.entries)
      if (!_transport.contains(key.toLowerCase()) &&
          (home || !_signIns.contains(key.toLowerCase())))
        key: value,
  };
}
