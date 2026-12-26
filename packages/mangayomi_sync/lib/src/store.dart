class StoredRow {
  StoredRow({
    required this.entity,
    required this.clientId,
    required this.receivedAt,
    required this.updatedAt,
    this.deleted = false,
    this.naturalKey,
    this.parentClientId,
    this.data,
  });

  final String entity;
  final int clientId;

  int receivedAt;

  int updatedAt;
  bool deleted;

  String? naturalKey;

  int? parentClientId;

  String? data;

  StoredRow copy() => StoredRow(
    entity: entity,
    clientId: clientId,
    receivedAt: receivedAt,
    updatedAt: updatedAt,
    deleted: deleted,
    naturalKey: naturalKey,
    parentClientId: parentClientId,
    data: data,
  );
}

/// Synchronous so a whole request applies in one transaction
abstract interface class SyncStore {
  T transaction<T>(T Function() body);

  StoredRow? get(String entity, int clientId);

  void put(StoredRow row);

  List<StoredRow> liveByNaturalKey(String entity, String naturalKey);

  List<StoredRow> liveChildren(String entity, int parent);

  List<StoredRow> changes({
    String? entity,
    required bool deleted,
    required int after,
    required int limit,
  });

  int countChanges({String? entity, required bool deleted, required int after});
}
