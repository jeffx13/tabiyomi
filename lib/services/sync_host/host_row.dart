import 'package:isar_community/isar.dart';

part 'host_row.g.dart';

@collection
@Name('SyncHostRow')
class HostRow {
  Id id = Isar.autoIncrement;

  @Index(composite: [CompositeIndex('clientId')], unique: true)
  @Index(composite: [CompositeIndex('receivedAt')])
  @Index(composite: [CompositeIndex('naturalKey')])
  @Index(composite: [CompositeIndex('parentClientId')])
  late String entity;

  late int clientId;

  /// Unique host time, devices page by it and still get late offline edits
  @Index()
  late int receivedAt;

  late int updatedAt;

  bool deleted = false;

  String? naturalKey;

  int? parentClientId;

  /// For an alias, parentClientId holds the id it stands for
  String? data;
}
