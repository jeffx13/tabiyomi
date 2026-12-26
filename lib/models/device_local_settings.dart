import 'package:collection/collection.dart';
import 'package:mangayomi/models/settings.dart';

const deviceLocalSettingsKeys = {
  'namedLocalFolders',
  'removedLocalFolders',
  'downloadLocation',
  'earlierDownloadLocations',
  'autoBackupLocation',
  'booksFolderName',
  'lastTrackerLibraryLocation',
  'extensionServerPath',
  // Cloudflare cookies are tied to the user agent
  'androidProxyServer',
  'jrePath',
  'userAgent',
  'externalBrowser',
  'enableDiscordRpc',
  // App lock is per device
  'appLockEnabled',
  'appLockDelayMinutes',
  'secureScreen',
  'hideNotificationContent',
  'notifyNewChapters',
  'newChapterNotificationsOffered',
  'backupEncryptionEnabled',
  'startDatebackup',
  'backupFrequency',
  'hwdecMode',
  'enableHardwareAcceleration',
  'enableGpuNext',
  'useYUV420P',
  'useMpvConfig',
  'pipOnLeave',
  'keepAudioInBackground',
  'readerOrientation',
  'readerScreenBrightness',
  'volumeKeysPaging',
  'volumeKeysInverted',
  'forceLandscapePlayer',
  'playerVolume',
  'playerBrightness',
  'playerVideoFit',
  'playerVideoFilters',
  'fullScreenPlayer',
  'fullScreenReader',
  'bookReaderOptions',
  'barButtons',
  'barNames',
  'appUiScale',
  'tabBarStyle',
  'downloadQueuePaused',
  'keepScreenOnWhileDownloading',
  'incognitoMode',
  'skippedAppVersion',
  'skippedAppVersionAt',
  'checkForAppUpdates',
  'onboardingCompleted',
  'missingSourcesPutOff',
  'readerLockExplained',
  'updatesLastSeenAt',
  'sheetTabs',
  'changedSettings',
  'backupSignIns',
  'sourceCheckReport',
  'lastAutoLibraryUpdate',
  'libraryCheckedAt',
  'autoLibraryUpdateCursor',
};

const newInstallKeys = {
  'androidProxyServer',
  'enableDiscordRpc',
  'appLockDelayMinutes',
  'secureScreen',
  'hideNotificationContent',
  'backupEncryptionEnabled',
  'startDatebackup',
  'backupFrequency',
  'pipOnLeave',
  'keepAudioInBackground',
  'readerOrientation',
  'volumeKeysPaging',
  'volumeKeysInverted',
  'forceLandscapePlayer',
  'playerVideoFit',
  'playerVideoFilters',
  'fullScreenPlayer',
  'fullScreenReader',
  'bookReaderOptions',
  'barButtons',
  'barNames',
  'appUiScale',
  'tabBarStyle',
  'keepScreenOnWhileDownloading',
  'checkForAppUpdates',
  'readerLockExplained',
  'updatesLastSeenAt',
};

Set<String> notYetSet(Settings settings) {
  final now = settings.toJson(), first = Settings().toJson();
  const same = DeepCollectionEquality();
  return {
    for (final key in newInstallKeys)
      if (now[key] == null || same.equals(now[key], first[key])) key,
  };
}

// Keyed by local ids, so sync skips them and restore keeps them
const titleKeyedSettingsKeys = {
  ...categoryKeyedSettingsKeys,
  'sortChapterList',
  'chapterFilterDownloadedList',
  'chapterFilterUnreadList',
  'chapterFilterBookmarkedList',
  'updateErrorsList',
  'personalReaderModeList',
  'downloadQueueOrder',
  'filterScanlatorList',
  'personalPageModeList',
  'autoScrollPages',
  'chapterNumberDisplayMangaIds',
  'longStripTitles',
  'mutedNotificationTitles',
};

const categoryKeyedSettingsKeys = {
  'libraryLastCategoryIdMangas',
  'libraryLastCategoryIdAnime',
  'libraryLastCategoryIdNovel',
  'defaultMangaCategory',
  'defaultAnimeCategory',
  'defaultNovelCategory',
  'downloadNewChaptersCategories',
  'downloadNewChaptersExcludedCategories',
};

const connectionSettingsKeys = {
  'downloadedOnlyMode',
  'downloadOnlyOnWifi',
  'downloadRoomGb',
  'downloadAtHoursOnly',
  'downloadHoursFrom',
  'downloadHoursTo',
  'autoLibraryUpdateInterval',
  'autoLibraryUpdateWifiOnly',
  'allowConcurrentDownloads',
  'concurrentDownloads',
  'downloadDelaySeconds',
  'btServerPort',
  'scrubPictures',
  'mobileDataHeight',
  'cfProxyUrl',
  'doHEnabled',
  'doHProviderId',
  'customDohUrl',
};

const syncLocalSettingsKeys = {
  ...deviceLocalSettingsKeys,
  ...titleKeyedSettingsKeys,
  ...connectionSettingsKeys,
  'useFloatingNavigationBar',
};

Map<String, dynamic> sharedSettings(Settings settings) {
  final json = settings.toJson()..['cookiesList'] = [];
  syncLocalSettingsKeys.forEach(json.remove);
  // Sending null would erase what another device set up
  for (final key in ['lookupOptions', 'learningOptions']) {
    if (json[key] == null) json.remove(key);
  }
  return json;
}

/// Older apps reset missing keys, which would allow cellular downloads
Map<String, dynamic> settingsToSend(Settings settings) {
  final json = settings.toJson();
  return {
    ...sharedSettings(settings),
    for (final key in {
      ...connectionSettingsKeys,
      'fullScreenReader',
      'useFloatingNavigationBar',
    })
      key: json[key],
  };
}

Settings keepLocalSettings(
  Settings incoming,
  Settings current,
  Set<String> keys,
) {
  final merged = incoming.toJson();
  final local = current.toJson();
  for (final key in keys) {
    merged[key] = local[key];
  }
  return Settings.fromJson(merged)..id = current.id;
}
