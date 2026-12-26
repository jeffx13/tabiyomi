class TrackerAccount {
  const TrackerAccount({required this.id, this.name, this.avatarUrl});

  final String id;

  final String? name;

  final String? avatarUrl;
}

TrackerAccount anilistAccount(Map<String, dynamic> viewer) => TrackerAccount(
  id: viewer['id'].toString(),
  name: _text(viewer['name']),
  avatarUrl: _text((viewer['avatar'] as Map<String, dynamic>?)?['large']),
);

TrackerAccount malAccount(Map<String, dynamic> user) {
  final name = user['name'] as String;
  return TrackerAccount(
    id: name,
    name: name,
    avatarUrl: _text(user['picture']),
  );
}

TrackerAccount simklAccount(Map<String, dynamic> settings) {
  final user = settings['user'] as Map<String, dynamic>?;
  return TrackerAccount(
    id: '${(settings['account'] as Map<String, dynamic>)['id']}',
    name: _text(user?['name']),
    avatarUrl: _text(user?['avatar']),
  );
}

TrackerAccount kitsuAccount(Map<String, dynamic> data) {
  final attributes = data['attributes'] as Map<String, dynamic>;
  return TrackerAccount(
    id: data['id'].toString(),
    name: _text(attributes['name']) ?? _text(attributes['slug']),
    avatarUrl: _text(
      (attributes['avatar'] as Map<String, dynamic>?)?['original'],
    ),
  );
}

String? _text(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return value;
}
