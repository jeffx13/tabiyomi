import 'package:isar_community/isar.dart';
part 'sync_preference.g.dart';

@collection
@Name("Sync Preference")
class SyncPreference {
  Id? syncId;

  int? since;

  int? rowsSince;

  /// This device's clock, since uses the host's which may differ
  int? uploadedFrom;

  /// Older hosts drop words, so resend until one accepts them
  int? wordsSince;

  int? picksSince;

  int? daysSince;

  int? restoredAt;

  String? aheadRows;

  String? server;

  String? storage;

  String? hostName;

  bool? booksToo;

  bool? booksWifiOnly;

  String? hostFingerprint;

  List<String>? hostAddresses;

  bool hostEnabled = false;

  bool syncOn = false;

  int autoSyncFrequency = 0;

  int? lastSync;

  int? failingSince;

  String? failure;

  static const failureAway = 'away';
  static const failureUnpaired = 'unpaired';
  static const failureRefused = 'refused:';
  static const failureStorage = 'storage:';

  bool? copyBackups;

  String? copiedBackup;

  int? backupCopiedAt;
  int? backupCopiedSize;

  int? backupLimit;

  bool? hostKeepsNoBackups;

  SyncPreference({
    this.syncId,
    this.since,
    this.server,
    this.storage,
    this.hostName,
    this.hostFingerprint,
    this.hostAddresses,
    this.hostEnabled = false,
    this.syncOn = false,
    this.autoSyncFrequency = 0,
    this.lastSync,
    this.copyBackups,
  });

  SyncPreference.fromJson(Map<String, dynamic> json) {
    syncId = json['syncId'];
    since = json['since'];
    rowsSince = json['rowsSince'];
    server = json['server'];
    storage = json['storage'];
    hostName = json['hostName'];
    booksToo = json['booksToo'];
    booksWifiOnly = json['booksWifiOnly'];
    hostFingerprint = json['hostFingerprint'];
    hostAddresses = (json['hostAddresses'] as List?)?.cast<String>();
    hostEnabled = json['hostEnabled'] ?? false;
    syncOn = json['syncOn'] ?? false;
    autoSyncFrequency = json['autoSyncFrequency'] ?? 0;
    lastSync = json['lastSync'];
    failingSince = json['failingSince'];
    failure = json['failure'];
    picksSince = json['picksSince'];
    copyBackups = json['copyBackups'];
    copiedBackup = json['copiedBackup'];
    backupCopiedAt = json['backupCopiedAt'];
    backupCopiedSize = json['backupCopiedSize'];
    backupLimit = json['backupLimit'];
    hostKeepsNoBackups = json['hostKeepsNoBackups'];
  }

  Map<String, dynamic> toJson() => {
    'syncId': syncId,
    'since': since,
    'rowsSince': rowsSince,
    'server': server,
    'storage': storage,
    'hostName': hostName,
    'booksToo': booksToo,
    'booksWifiOnly': booksWifiOnly,
    'hostFingerprint': hostFingerprint,
    'hostAddresses': hostAddresses,
    'hostEnabled': hostEnabled,
    'syncOn': syncOn,
    'autoSyncFrequency': autoSyncFrequency,
    'lastSync': lastSync,
    'failingSince': failingSince,
    'failure': failure,
    'picksSince': picksSince,
    'copyBackups': copyBackups,
    'copiedBackup': copiedBackup,
    'backupCopiedAt': backupCopiedAt,
    'backupCopiedSize': backupCopiedSize,
    'backupLimit': backupLimit,
    'hostKeepsNoBackups': hostKeepsNoBackups,
  };

  static const thisDeviceHost = 'mangayomi-sync://this-device';

  @ignore
  List<String> get peerAddresses => [
    ?server,
    for (final address in hostAddresses ?? const <String>[])
      if (address != server) address,
  ];

  static const webDav = 'webdav';
  static const googleDrive = 'drive';

  @ignore
  bool get isConnected =>
      (server?.isNotEmpty ?? false) &&
      (hostFingerprint != null || server == thisDeviceHost || storage != null);

  bool stuck(DateTime now) =>
      syncOn &&
      isConnected &&
      failingSince != null &&
      now.millisecondsSinceEpoch - failingSince! >= Duration.millisecondsPerDay;
}
