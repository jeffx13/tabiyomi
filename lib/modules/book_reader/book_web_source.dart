import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/book_reader/book_phone.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/utils.dart' show getSource;

class BookWebSource {
  BookWebSource(this.book, this.phone, this.context);

  final OpenBook book;
  final BookPhone phone;
  final BuildContext context;

  Source? get _source {
    final manga = book.manga;
    return getSource(
      manga.lang!,
      manga.source!,
      manga.sourceId,
      installedOnly: true,
    );
  }

  Future<bool> open(Chapter row) async {
    final source = _source;
    if (source == null || row.url == null) return false;
    await phone.coveredBy(
      context.push(
        '/mangawebview',
        extra: {
          'url': row.url!.startsWith('http')
              ? row.url!
              : row.url!.atSite(source.baseUrl),
          'sourceId': source.id.toString(),
          'title': row.name ?? '',
        },
      ),
    );
    // The cached text may be the signed-out version of the page
    await ChapterCache().removeText(row);
    return context.mounted;
  }
}
