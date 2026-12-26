import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/reader/decoded_image_budget.dart';
import 'package:mangayomi/services/reader/page_ground.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/http/page_load_error.dart';

class UChapDataPreload {
  Chapter? chapter;
  Directory? directory;
  PageUrl? pageUrl;
  bool? isLocale;
  int? index;
  GetChapterPagesModel? chapterUrlModel;
  int? pageIndex;
  bool isTransitionPage;
  Chapter? nextChapter;
  String? mangaName;
  bool? isLastChapter;
  Rect? srcRect;

  String? localImagePath;

  double? loadedHeight;
  double? loadedWidth;

  Size? imageSize;

  bool animated = false;

  int loads = 0;

  bool retried = false;

  PageLoadError? failure;
  DateTime? failedAt;

  void fail(PageLoadError error, [DateTime? at]) {
    failure = error;
    failedAt = at ?? DateTime.now();
  }

  final ValueNotifier<PageGround?> ground = ValueNotifier(null);
  String? groundFile;

  final ValueNotifier<int> reload = ValueNotifier(0);

  void loadAgain() {
    failure = null;
    reload.value++;
  }

  Image? _decodedImage;

  Image? get decodedImage {
    final image = _decodedImage;
    if (image != null) DecodedImageBudget.instance.touch(this);
    return image;
  }

  set decodedImage(Image? image) {
    _decodedImage = image;
    if (image == null) {
      DecodedImageBudget.instance.unregister(this);
    } else {
      DecodedImageBudget.instance.register(
        this,
        image.width * image.height * 4,
        _releaseDecodedImage,
      );
    }
  }

  /// Safe to dispose: widgets hold their own clone
  void _releaseDecodedImage() {
    _decodedImage?.dispose();
    _decodedImage = null;
  }

  String? resolvedFilePath;

  UChapDataPreload(
    this.chapter,
    this.directory,
    this.pageUrl,
    this.isLocale,
    this.index,
    this.chapterUrlModel,
    this.pageIndex, {
    this.isTransitionPage = false,
    this.nextChapter,
    this.mangaName,
    this.isLastChapter = false,
    this.srcRect,
    this.localImagePath,
  });

  String get widgetKey {
    final part = srcRect == null
        ? ''
        : '-${srcRect!.left.round()}-${srcRect!.top.round()}';
    final again = loads == 0 ? '' : '-$loads';
    return '${chapter?.id}-${index ?? "end"}$part$again';
  }

  UChapDataPreload recut(Rect? rect, Size size) =>
      UChapDataPreload(
          chapter,
          directory,
          pageUrl,
          isLocale,
          index,
          chapterUrlModel,
          pageIndex,
          srcRect: rect,
          localImagePath: localImagePath,
        )
        ..resolvedFilePath = resolvedFilePath
        ..loadedWidth = size.width
        ..loadedHeight = size.height
        ..imageSize = rect == null ? size : null;

  UChapDataPreload.transition({
    required Chapter currentChapter,
    required this.nextChapter,
    required String this.mangaName,
    required int this.pageIndex,
    this.isLastChapter = false,
  }) : chapter = currentChapter,
       isTransitionPage = true,
       directory = null,
       pageUrl = null,
       isLocale = null,
       index = null,
       chapterUrlModel = null,
       srcRect = null,
       localImagePath = null;
}
