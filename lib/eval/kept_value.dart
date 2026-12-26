import 'dart:convert';
import 'dart:typed_data';

String encodeKept(Object? value) {
  if (value is Uint8List) return jsonEncode({'bytes': base64Encode(value)});
  if (value is String && decodeKept(value) == value) return value;
  return jsonEncode(value);
}

Object? decodeKept(String kept) {
  try {
    return switch (jsonDecode(kept)) {
      {'bytes': final String bytes} => base64Decode(bytes),
      final decoded => decoded,
    };
  } on FormatException {
    return kept;
  }
}
