import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';
import 'package:mangayomi/services/trackers/source_links.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/toast.dart';

class TrackerSignIn {
  const TrackerSignIn(this.syncId, {this.onSignedIn});

  final int syncId;
  final void Function()? onSignedIn;

  TrackPreference? get account => trackRepository.getPreferenceById(syncId);

  Future<void> login(TrackPreference account) async {
    final previous = this.account;
    await trackRepository.savePreference(account);
    if (previous != null && previous.username != account.username) {
      await _clearLibraryCache();
    }
    if (previous == null) {
      await linkBySourceIds(mangaRepository.getFavorites());
    }
    onSignedIn?.call();
  }

  Future<void> expired(String tracker) async {
    final out = logout();
    botToast(localizedMessage((l10n) => l10n.tracker_token_expired(tracker)));
    await out;
  }

  Future<void> logout() async {
    await trackRepository.deletePreference(syncId);
    await _clearLibraryCache();
  }

  Future<void> _clearLibraryCache() =>
      trackerLibraryCacheRepository.deleteByTracker(syncId);
}
