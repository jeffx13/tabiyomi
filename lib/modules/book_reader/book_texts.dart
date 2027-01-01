import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/services/local_books/epub_structure.dart';
import 'package:mangayomi/services/local_books/txt_book.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';

class WebTexts {
  WebTexts(this._providers);

  final ProviderContainer _providers;
  final _last = <int, Future<String>>{};

  Future<bool> changed(Chapter row) async {
    final kept = _last.remove(row.id);
    try {
      return kept != null && await kept != await of(row);
    } catch (_) {
      return false;
    }
  }

  Future<String> of(Chapter row) {
    final id = row.id!;
    if (_last[id] case final loading?) return loading;
    if (_last.length > 3) _last.remove(_last.keys.first);
    final text = _last[id] = _providers
        .read(getHtmlContentProvider(chapter: row).future)
        .then((content) => content.$1);
    text.then(
      (_) {},
      onError: (_) {
        _last.remove(id);
      },
    );
    return text;
  }
}

class PageTexts {
  PageTexts(this._ask);

  Future<dynamic> Function(int section)? _ask;
  final _kept = <int, String>{};

  Future<String> of(int section) async {
    if (_kept[section] case final text?) return text;
    final text = await _ask?.call(section) as String?;
    if (text == null) {
      throw localizedMessage((l10n) => l10n.book_cannot_open_now);
    }
    return _kept[section] = text;
  }

  void close() => _ask = null;
}

/// Must throw, or an unreadable file's chapters get marked read
Future<String?> epubText(
  String path,
  String href, {
  required String madeFrom,
}) async {
  try {
    // The cache may be cleared during read aloud
    final epub = await File(path).exists() ? path : await asEpub(madeFrom);
    return await readEpubEntryTextInIsolate(epub, href);
  } catch (e) {
    AppLogger.log('book reader: read aloud: $e', logLevel: LogLevel.warning);
    throw localizedMessage((l10n) => l10n.book_cannot_open_now);
  }
}
