library;

final _square = RegExp(r'\[[^\[\]]*\]|［[^［］]*］');
final _round = RegExp(r'\([^()]*\)|（[^（）]*）');
final _notes = RegExp('[♪♫♬♩]+');
final _speaker = RegExp(r"^[A-Z][A-Z0-9 .'&#]*[A-Z0-9.]\s*[:：](\s+|$)");
final _dash = RegExp(r'^[-–—―－]+(?!\d)\s*');
final _colon = RegExp(r'^[:：]\s*');
final _spaces = RegExp(r'[ \t]{2,}');
final _said = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _lowercase = RegExp(r'\p{Ll}', unicode: true);

final _sentence = RegExp(r'[.!?…。！？]');

String plainSubtitle(String text) {
  final rows = <String>[];
  for (final row in text.replaceAll(_square, '').split('\n')) {
    var plain = _bare(row.replaceAll(_notes, ''));
    plain = plain.replaceAllMapped(_round, (m) {
      final inside = m[0]!.substring(1, m[0]!.length - 1);
      if (_sentence.hasMatch(inside)) return m[0]!;
      final leads = m.start == 0;
      final shouted = !_lowercase.hasMatch(inside) && inside.contains(' ');
      return leads || shouted ? '' : m[0]!;
    });
    plain = _bare(plain).replaceAll(_spaces, ' ');
    if (plain.isNotEmpty && (plain == row.trim() || _said.hasMatch(plain))) {
      rows.add(plain);
    }
  }
  return rows.join('\n');
}

String _bare(String row) => row
    .trim()
    .replaceFirst(_dash, '')
    .replaceFirst(_speaker, '')
    .replaceFirst(_colon, '')
    .trim();
