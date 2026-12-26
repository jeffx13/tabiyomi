import 'dart:math' as math;

import 'package:collection/collection.dart';

typedef _Model = ({
  String vendor,
  bool variant,
  int created,
  double price,
  List<String>? efforts,
});

typedef ModelRating = ({int score, bool estimated});

List<Object?> modelRatingsExtract(Object? answer) {
  final data = answer is Map ? answer['data'] : null;
  return [
    for (final m in data is List ? data : const [])
      if (m is Map && m['id'] is String)
        {
          'id': m['id'],
          'canonical_slug': ?m['canonical_slug'],
          'created': ?m['created'],
          if (m['pricing'] case final Map price)
            'pricing': {'completion': price['completion']},
          if (m['reasoning'] case {'supported_efforts': final List efforts})
            'reasoning': {'supported_efforts': efforts},
        },
  ];
}

List<Object?> modelVotesExtract(Object? answer) => [
  if (answer case {'rows': final List rows})
    for (final row in rows)
      if (row case {
        'row': {
          'model_name': final String name,
          'rating': final num rating,
          'vote_count': final num votes,
        },
      })
        [name, rating.round(), votes.round()],
];

final _edition = RegExp(
  r'-(20\d\d-\d\d-\d\d|20\d{6}|(0[1-9]|1[0-2])-20\d\d|2[3-9](0[1-9]|1[0-2])|'
  r'(0[1-9]|1[0-2])([0-2]\d|3[01])|00\d)$',
);

String _name(String name, {bool edition = true}) {
  var n = name
      .replaceAll(RegExp(r'\([^)]*\)'), '')
      .trim()
      .toLowerCase()
      .replaceFirst('~', '')
      .split('/')
      .last
      .replaceAll(RegExp('[ _]+'), '-');
  n = n.replaceFirst(
    RegExp(r':(free|latest|batch|tee|extended|thinking)$'),
    '',
  );
  n = n.replaceFirst(RegExp(r'-latest$'), '');
  if (!edition) n = n.replaceFirst(_edition, '');
  // Don't turn "3-8b" (version 3, 8B weights) into 3.8
  return n.replaceAll(RegExp(r'(?<=\d)-(?=\d{1,2}(-|$))'), '.');
}

String _core(String name) => _name(name, edition: false).replaceAll(
  RegExp(
    r'^meta-|-(preview|instruct|it|chat|exp|thinking|reasoning|instant|versatile)(?=-|$)',
  ),
  '',
);

double? _size(String name) => double.tryParse(
  RegExp(r'(?<![a-z0-9.])(\d+(?:\.\d+)?)b(?![a-z])')
          .firstMatch(name.toLowerCase())?[1] ??
      '',
);

String _vendor(String id) => id.contains('/')
    ? id.substring(0, id.indexOf('/')).replaceFirst('~', '').toLowerCase()
    : '';

class ModelRatings {
  ModelRatings([
    List<Object?> models = const [],
    List<Object?> votes = const [],
  ]) {
    for (final vote in votes) {
      if (vote case [final String name, final num rating, final num count]) {
        if (_size(name) case final size?) {
          _sized.add((size: size, rating: rating.toDouble()));
        }
        for (final (table, key) in [
          (_voted, _name(name, edition: false)),
          (_alike, _core(name)),
        ]) {
          if (count > (table[key]?.votes ?? -1)) {
            table[key] = (rating: rating.toDouble(), votes: count);
          }
        }
      }
    }
    _ladder = [for (final v in _voted.values) v.rating]..sort();
    final points = <({double days, double price, double rating})>[];
    for (final m in models.whereType<Map>()) {
      final id = '${m['id']}';
      final slug = m['canonical_slug'];
      final created = m['created'];
      final price = switch (m['pricing']) {
        {'completion': final Object p} => double.tryParse('$p') ?? 0.0,
        _ => 0.0,
      };
      final model = (
        vendor: _vendor(id),
        variant: id.startsWith('~') || id.contains(':'),
        created: created is num ? created.toInt() : 0,
        price: price,
        efforts: switch (m['reasoning']) {
          {'supported_efforts': final List e} when e.isNotEmpty => [
            for (final effort in e) '$effort',
          ],
          _ => null,
        },
      );
      for (final name in {_name(id), if (slug is String) _name(slug)}) {
        (_named[name] ??= []).add(model);
      }
      final rating = _ratingOf(id);
      if (rating != null && price > 0 && model.created > 0) {
        points.add((
          days: model.created / 86400,
          price: math.log(price),
          rating: rating,
        ));
      }
    }
    _fit = _leastSquares(points);
  }

  final _voted = <String, ({double rating, num votes})>{};
  final _alike = <String, ({double rating, num votes})>{};

  final _sized = <({double size, double rating})>[];

  late final List<double> _ladder;

  final _named = <String, List<_Model>>{};

  List<double>? _fit;

  bool get isEmpty => _named.isEmpty && _voted.isEmpty;

  double? _ratingOf(String model) =>
      (_voted[_name(model, edition: false)] ?? _alike[_core(model)])?.rating;

  _Model? _find(String model) {
    final vendor = _vendor(model);
    for (final name in [_name(model), _name(model, edition: false)]) {
      var found = _named[name];
      if (found == null) continue;
      final own = [...found.where((m) => m.vendor == vendor)];
      if (own.isNotEmpty) found = own;
      if (found.any((m) => m.vendor != found!.first.vendor)) return null;
      return found.where((m) => !m.variant).firstOrNull ?? found.first;
    }
    return null;
  }

  final _rated = <String, ModelRating?>{};

  ModelRating? rate(String model) =>
      _rated.putIfAbsent(model, () => _rate(model));

  ModelRating? _rate(String model) {
    if (_ladder.isEmpty) return null;
    int beats(double rating) =>
        (100 * lowerBound(_ladder, rating) / _ladder.length).round();
    if (_ratingOf(model) case final rating?) {
      return (score: beats(rating), estimated: false);
    }
    final m = _find(model);
    final fit = _fit;
    if (m == null || fit == null || m.price <= 0 || m.created <= 0) return null;
    var rating =
        fit[0] + fit[1] * m.created / 86400 + fit[2] * math.log(m.price);
    if (_size(model) case final size?) {
      final like = [
        for (final v in _sized)
          if (v.size <= size * 2) v.rating,
      ];
      if (like.isNotEmpty) rating = math.min(rating, like.max);
    }
    return (score: beats(rating), estimated: true);
  }

  List<String>? efforts(String model) => _find(model)?.efforts;
}

List<double>? _leastSquares(
  List<({double days, double price, double rating})> points,
) {
  if (points.length < 3) return null;
  final mean = points.fold(0.0, (sum, p) => sum + p.days) / points.length;
  final rows = List.generate(3, (_) => List.filled(4, 0.0));
  for (final p in points) {
    final x = [1.0, p.days - mean, p.price];
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 3; j++) {
        rows[i][j] += x[i] * x[j];
      }
      rows[i][3] += x[i] * p.rating;
    }
  }
  for (var i = 0; i < 3; i++) {
    if (rows[i][i].abs() < 1e-9) return null;
    for (var k = 0; k < 3; k++) {
      if (k == i) continue;
      final f = rows[k][i] / rows[i][i];
      for (var j = i; j < 4; j++) {
        rows[k][j] -= f * rows[i][j];
      }
    }
  }
  final [a, b, c] = [for (var i = 0; i < 3; i++) rows[i][3] / rows[i][i]];
  return [a - b * mean, b, c];
}

ModelRatings modelRatings = ModelRatings();
