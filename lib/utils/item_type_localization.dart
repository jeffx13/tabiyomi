import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';

extension ItemTypeLocalization on ItemType {
  String localized(AppLocalizations l10n) {
    switch (this) {
      case ItemType.manga:
        return l10n.manga;
      case ItemType.anime:
        return l10n.anime;
      case ItemType.novel:
        return l10n.novel;
    }
  }

  String localizedMany(AppLocalizations l10n) =>
      this == ItemType.novel ? l10n.novels : localized(l10n);

  String localizedSources(AppLocalizations l10n) {
    switch (this) {
      case ItemType.manga:
        return l10n.manga_sources;
      case ItemType.anime:
        return l10n.anime_sources;
      case ItemType.novel:
        return l10n.novel_sources;
    }
  }

  String localizedExtensions(AppLocalizations l10n) {
    switch (this) {
      case ItemType.manga:
        return l10n.manga_extensions;
      case ItemType.anime:
        return l10n.anime_extensions;
      case ItemType.novel:
        return l10n.novel_extensions;
    }
  }

  String markAs(
    AppLocalizations l10n, {
    required bool read,
    bool heard = false,
  }) => switch ((this, read)) {
    (ItemType.anime, true) => heard ? l10n.mark_as_heard : l10n.mark_as_seen,
    (ItemType.anime, false) =>
      heard ? l10n.mark_as_unheard : l10n.mark_as_unseen,
    (_, true) => l10n.mark_as_read,
    (_, false) => l10n.mark_as_unread,
  };

  String markShort(
    AppLocalizations l10n, {
    required bool read,
    bool heard = false,
  }) => switch ((this, read)) {
    (ItemType.anime, true) => heard ? l10n.bar_mark_heard : l10n.bar_mark_seen,
    (ItemType.anime, false) =>
      heard ? l10n.bar_mark_unheard : l10n.bar_mark_unseen,
    (_, true) => l10n.bar_mark_read,
    (_, false) => l10n.bar_mark_unread,
  };

  String markedAs(
    AppLocalizations l10n, {
    required bool read,
    bool heard = false,
  }) => switch ((this, read)) {
    (ItemType.anime, true) =>
      heard ? l10n.marked_as_heard : l10n.marked_as_seen,
    (ItemType.anime, false) =>
      heard ? l10n.marked_as_unheard : l10n.marked_as_unseen,
    (_, true) => l10n.marked_as_read,
    (_, false) => l10n.marked_as_unread,
  };

  String markPrevious(AppLocalizations l10n, {bool heard = false}) =>
      this != ItemType.anime
      ? l10n.mark_previous_as_read
      : heard
      ? l10n.mark_previous_as_heard
      : l10n.mark_previous_as_seen;

  String markAll(AppLocalizations l10n, {bool heard = false}) =>
      this != ItemType.anime
      ? l10n.mark_all_as_read
      : heard
      ? l10n.mark_all_as_heard
      : l10n.mark_all_as_seen;

  String finished(AppLocalizations l10n, {bool heard = false}) =>
      this != ItemType.anime
      ? l10n.read_count
      : heard
      ? l10n.heard_count
      : l10n.watched_count;

  String unfinished(AppLocalizations l10n, {bool heard = false}) =>
      this != ItemType.anime
      ? l10n.unread
      : heard
      ? l10n.unheard
      : l10n.unwatched;
}
