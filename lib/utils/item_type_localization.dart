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

  String markAs(AppLocalizations l10n, {required bool read}) =>
      switch ((this, read)) {
        (ItemType.anime, true) => l10n.mark_as_seen,
        (ItemType.anime, false) => l10n.mark_as_unseen,
        (_, true) => l10n.mark_as_read,
        (_, false) => l10n.mark_as_unread,
      };

  String markShort(AppLocalizations l10n, {required bool read}) =>
      switch ((this, read)) {
        (ItemType.anime, true) => l10n.bar_mark_seen,
        (ItemType.anime, false) => l10n.bar_mark_unseen,
        (_, true) => l10n.bar_mark_read,
        (_, false) => l10n.bar_mark_unread,
      };

  String markedAs(AppLocalizations l10n, {required bool read}) =>
      switch ((this, read)) {
        (ItemType.anime, true) => l10n.marked_as_seen,
        (ItemType.anime, false) => l10n.marked_as_unseen,
        (_, true) => l10n.marked_as_read,
        (_, false) => l10n.marked_as_unread,
      };
}
