import 'package:flutter/widgets.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

String getMangaStatusName(Status status, BuildContext context) {
  final l10n = l10nLocalizations(context)!;
  return switch (status) {
    Status.ongoing => l10n.ongoing,
    Status.onHiatus => l10n.on_hiatus,
    Status.canceled => l10n.canceled,
    Status.completed => l10n.completed,
    Status.publishingFinished => l10n.publishing_finished,
    _ => l10n.unknown,
  };
}

String getTrackStatus(TrackStatus status, BuildContext context) {
  final l10n = l10nLocalizations(context)!;
  return switch (status) {
    TrackStatus.watching => l10n.watching,
    TrackStatus.reWatching => l10n.re_watching,
    TrackStatus.planToWatch => l10n.plan_to_watch,
    TrackStatus.reading => l10n.reading,
    TrackStatus.completed => l10n.tracker_status_completed,
    TrackStatus.onHold => l10n.on_hold,
    TrackStatus.dropped => l10n.dropped,
    TrackStatus.planToRead => l10n.plan_to_read,
    TrackStatus.reReading => l10n.re_reading,
  };
}
