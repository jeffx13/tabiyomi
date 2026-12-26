import 'package:collection/collection.dart';
import 'package:mangayomi/models/book_annotation.dart';

typedef BookTick = ({double f, int depth, String label, String href});

List<BookTick> ticksIn(Map<String, dynamic> m) {
  final ticks = [
    for (final t in (m['ticks'] as List? ?? const []).cast<Map>())
      (
        f: (t['f'] as num).toDouble(),
        depth: (t['depth'] as num?)?.toInt() ?? 0,
        label: '${t['label'] ?? ''}',
        href: '${t['href'] ?? ''}',
      ),
  ];
  mergeSort(ticks, compare: (a, b) => a.f.compareTo(b.f));
  return ticks;
}

double fractionOf(Map<String, dynamic>? m) =>
    (m?['fraction'] as num?)?.toDouble() ?? 0;

Object? chapterBeside(
  List<BookTick> ticks,
  Map<String, dynamic>? at,
  int step,
) {
  if (at == null || ticks.isEmpty) return null;
  const noise = 1e-9;
  final start = (at['start'] as num?)?.toDouble() ?? 0;
  final end = (at['fraction'] as num?)?.toDouble() ?? start;
  final href = (at['toc'] as Map?)?['href'];
  final here =
      ticks.firstWhereOrNull((t) => t.href == href) ??
      ticks.lastWhereOrNull((t) => t.f <= start + noise);
  final f = here?.f ?? -1;
  if (step > 0) return ticks.firstWhereOrNull((t) => t.f > f + noise)?.href;
  if (here != null && start - f > (end - start) / 2 + noise) return here.href;
  return ticks.lastWhereOrNull((t) => t.f < f - noise)?.href ??
      ((here?.f ?? start) > noise ? 0 : null);
}

Map<String, dynamic> openingPlace({
  required Map<String, dynamic>? at,
  required String? pendingCfi,
  required int index,
  required String section,
  required bool web,
  required Map<String, dynamic>? saved,
  required String? lastPageRead,
  required bool fresh,
}) {
  if (at != null && at['failed'] != true) {
    return {'cfi': at['stored'] ?? at['cfi'], 'index': at['index']};
  }
  if (pendingCfi != null) return {'cfi': pendingCfi, 'index': index};
  final id = web ? '$index' : section;
  if (saved?['cfi'] case final String cfi when cfi.isNotEmpty) {
    return {'cfi': cfi, 'index': index, 'section': ?saved?['section']};
  }
  final spoken = saved?['after'] is String;
  if (saved?['section'] case final String s
      when s.isNotEmpty && !web || spoken) {
    return {
      'section': web ? id : s,
      'fraction': (saved?['at'] as num?) ?? 0,
      if (spoken) ...{
        'start': saved?['start'],
        'before': saved?['before'],
        'after': saved?['after'],
      },
    };
  }
  final f = double.tryParse(lastPageRead ?? '') ?? 0;
  if (id.isNotEmpty && f > 0 && f < 1) return {'section': id, 'fraction': f};
  if (web || id.isEmpty || (fresh && index <= 0)) {
    return web && index > 0 ? {'section': id} : {};
  }
  return {'section': id};
}

int compareInBook(
  BookAnnotation a,
  BookAnnotation b,
  List<String> sectionIds,
) => compareCfi(_cfiNow(a, sectionIds), _cfiNow(b, sectionIds));

String _cfiNow(BookAnnotation a, List<String> sectionIds) {
  final step = a.cfi.indexOf('!');
  final index = a.sectionId.isEmpty ? -1 : sectionIds.indexOf(a.sectionId);
  return step < 0 || index < 0
      ? a.cfi
      : 'epubcfi(/6/${2 * index + 2}${a.cfi.substring(step)}';
}
