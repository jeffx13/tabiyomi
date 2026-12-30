import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/modules/manga_reader/utils/page_image.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/http/page_load_error.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/utils/error_toast.dart';

class PageRecovery {
  PageRecovery({
    required this.pages,
    required this.listPages,
    required this.onRenewed,
    this.now = DateTime.now,
  });

  final List<UChapDataPreload> Function() pages;

  final Future<GetChapterPagesModel> Function(Chapter chapter) listPages;

  final Future<void> Function() onRenewed;

  final DateTime Function() now;

  static const approachWait = Duration(seconds: 10);

  static const linkLifetime = Duration(minutes: 10);

  static const renewalWait = Duration(minutes: 2);

  final _renewing = <int?, Future<bool>>{};
  final _renewedAt = <int?, DateTime>{};

  Future<bool> recover(
    UChapDataPreload page,
    PageLoadError error,
    String? url,
  ) async {
    page.fail(error, now());
    final listedAt = page.chapterUrlModel?.listedAt;
    final old = listedAt != null && now().difference(listedAt) > linkLifetime;
    if (!error.linkDead && !(error.retryable && old)) return false;
    await renew(page.chapter!);
    return page.pageUrl?.url != url;
  }

  Future<bool> renew(Chapter chapter, {bool asked = false}) {
    final id = chapter.id;
    if (_renewing[id] case final running?) return running;
    final last = _renewedAt[id];
    if (!asked && last != null && now().difference(last) < renewalWait) {
      return Future.value(false);
    }
    _renewedAt[id] = now();
    return _renewing[id] = _renew(chapter).whenComplete(() {
      _renewing.remove(id);
    });
  }

  Future<bool> _renew(Chapter chapter) async {
    final own = [
      for (final page in pages())
        if (!page.isTransitionPage && page.chapter?.id == chapter.id) page,
    ];
    final model = own.firstOrNull?.chapterUrlModel;
    if (model == null) return false;
    final GetChapterPagesModel fresh;
    try {
      for (final page in own) {
        page.resolvedFilePath ??= await page.getLocalFilePath;
      }
      fresh = await listPages(chapter);
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'reader_page_links');
      return false;
    }
    final links = fresh.pageUrls;
    if (links.length != model.pageUrls.length) return false;
    bool same(PageUrl? a, PageUrl b) =>
        a?.url == b.url &&
        mapEquals(a?.headers, b.headers) &&
        mapEquals(a?.forSource, b.forSource);
    var changed = false;
    for (final page in own) {
      final link = links[page.index!];
      if (same(page.pageUrl, link)) continue;
      changed = true;
      page.pageUrl = link;
    }
    model.pageUrls.setAll(0, links);
    model.listedAt = fresh.listedAt;
    if (changed) await onRenewed();
    return changed;
  }

  Iterable<(int, UChapDataPreload)> _near(int read) sync* {
    final all = pages();
    for (var i = max(0, read - 1); i <= read + 3 && i < all.length; i++) {
      yield (i, all[i]);
    }
  }

  bool mayFetch(UChapDataPreload page) {
    final error = page.failure;
    return error == null ||
        error.reason != PageFailure.other && _waited(page, approachWait);
  }

  bool _waited(UChapDataPreload page, Duration wait) =>
      now().difference(page.failedAt!) >= wait;

  void approach(int read, {bool arrived = true}) {
    for (final (i, page) in _near(read)) {
      final error = page.failure;
      if (error == null || error.reason == PageFailure.other) continue;
      if (arrived && (i - read).abs() <= 1 || _waited(page, approachWait)) {
        page.loadAgain();
      }
    }
  }

  void wake(int read) {
    for (final (_, page) in _near(read)) {
      final error = page.failure;
      if (error != null && error.reason != PageFailure.other) page.loadAgain();
    }
  }

  Future<void> retry(UChapDataPreload page, int read) async {
    final again = {
      page,
      for (final (_, near) in _near(read))
        if (near.failure != null) near,
    };
    final dead = {
      for (final page in again)
        if (page.failure?.linkDead ?? false) page.chapter!,
    };
    for (final chapter in dead) {
      await renew(chapter, asked: true);
    }
    for (final page in again) {
      page.loadAgain();
    }
  }

  Future<bool> reload(UChapDataPreload page) async {
    final chapter = page.chapter!;
    if (!await renew(chapter, asked: true)) return false;
    for (final page in pages()) {
      if (page.failure != null && page.chapter?.id == chapter.id) {
        page.loadAgain();
      }
    }
    return true;
  }
}
