import 'dart:convert';

/// Keep deleted ones as tombstones or sync brings them back
class BookAnnotation {
  BookAnnotation({
    required this.id,
    required this.cfi,
    this.sectionId = '',
    this.kind = 'highlight',
    this.text = '',
    this.color = 'yellow',
    this.underline = false,
    this.note = '',
    this.page = '',
    required this.created,
    required this.updated,
    this.deleted = false,
  });

  final String id;
  final String cfi;

  final String sectionId;

  final String kind;

  final String text;
  final String color;
  final bool underline;
  final String note;

  final String page;

  final int created;
  final int updated;
  final bool deleted;

  bool get isBookmark => kind == 'bookmark';

  factory BookAnnotation.fromJson(Map<String, dynamic> json) => BookAnnotation(
    id: json['id'] as String,
    cfi: json['cfi'] as String? ?? '',
    sectionId: json['sectionId'] as String? ?? '',
    kind: json['kind'] as String? ?? 'highlight',
    text: json['text'] as String? ?? '',
    color: json['color'] as String? ?? 'yellow',
    underline: json['underline'] as bool? ?? false,
    note: json['note'] as String? ?? '',
    page: json['page'] as String? ?? '',
    created: (json['created'] as num?)?.toInt() ?? 0,
    updated: (json['updated'] as num?)?.toInt() ?? 0,
    deleted: json['deleted'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'cfi': cfi,
    if (sectionId.isNotEmpty) 'sectionId': sectionId,
    'kind': kind,
    if (text.isNotEmpty && !deleted) 'text': text,
    if (kind == 'highlight') 'color': color,
    if (underline) 'underline': true,
    if (note.isNotEmpty && !deleted) 'note': note,
    if (page.isNotEmpty && !deleted) 'page': page,
    'created': created,
    'updated': updated,
    if (deleted) 'deleted': true,
  };

  BookAnnotation asDeleted(int updated) => BookAnnotation(
    id: id,
    cfi: cfi,
    sectionId: sectionId,
    kind: kind,
    text: text,
    color: color,
    underline: underline,
    note: note,
    page: page,
    created: created,
    updated: updated,
    deleted: true,
  );
}

List<BookAnnotation> decodeAnnotations(String? json) {
  if (json == null || json.isEmpty) return [];
  final Object? list;
  try {
    list = jsonDecode(json);
  } on FormatException {
    return [];
  }
  if (list is! List) return [];
  final out = <BookAnnotation>[];
  for (final e in list) {
    if (e is! Map<String, dynamic> || e['id'] is! String) continue;
    try {
      out.add(BookAnnotation.fromJson(e));
    } catch (_) {}
  }
  return out;
}

String? encodeAnnotations(List<BookAnnotation> list) =>
    list.isEmpty ? null : jsonEncode([for (final a in list) a.toJson()]);

/// Returns local itself when nothing changed, callers check identity
String? mergeAnnotations(String? local, String? remote) {
  final mine = decodeAnnotations(local);
  final theirs = decodeAnnotations(remote);
  final byId = {for (final a in mine) a.id: a};
  var changed = false;
  for (final a in theirs) {
    final own = byId[a.id];
    if (own == null || a.updated > own.updated) {
      byId[a.id] = a;
      changed = true;
    }
  }
  if (!changed) return local;
  final merged = byId.values.toList()
    ..sort((a, b) => a.created.compareTo(b.created));
  return encodeAnnotations(merged);
}

int compareCfi(String a, String b) {
  List<num> steps(String cfi) {
    var s = cfi.startsWith('epubcfi(') && cfi.endsWith(')')
        ? cfi.substring(8, cfi.length - 1)
        : cfi;
    final range = s.split(',');
    if (range.length == 3) s = range[0] + range[1];
    s = s.replaceAll(RegExp(r'\[[^\]]*\]'), '');
    return [
      for (final m in RegExp(r'\d+(?:\.\d+)?').allMatches(s)) num.parse(m[0]!),
    ];
  }

  final x = steps(a), y = steps(b);
  for (var i = 0; i < x.length && i < y.length; i++) {
    final c = x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}
