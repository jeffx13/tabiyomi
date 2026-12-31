import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/episode_match.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/connectivity.dart';
import 'package:mangayomi/utils/duration_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';
import 'package:shiori/shiori.dart';

extension EpisodePictures on WidgetRef {
  ImageProvider? episodeImage(
    Chapter chapter,
    Manga manga,
    EpisodeDetail? web,
  ) {
    final image = switch (episodePicture(chapter, manga, web)) {
      (url: null, still: _) => null,
      (:final url?, still: true) => coverProvider(url),
      (:final url?, still: false) => sourcePicture(url, manga, this),
    };
    final missing = watch(
      missingPicturesProvider.select((missing) => missing.contains(image)),
    );
    return missing ? null : image;
  }
}

final missingPicturesProvider =
    NotifierProvider.autoDispose<MissingPictures, Set<ImageProvider>>(
      MissingPictures.new,
    );

class MissingPictures extends Notifier<Set<ImageProvider>> {
  StreamSubscription<void>? _back;

  @override
  Set<ImageProvider> build() {
    ref.onDispose(() {
      _back?.cancel();
      _back = null;
    });
    return const {};
  }

  void add(ImageProvider image) {
    state = {...state, image};
    // Listen once, some systems emit right away and retry forever
    _back ??= connectionBack.listen((_) => askAgain(), onError: (Object _) {});
  }

  Future<void> askAgain() async {
    final these = state;
    await Future.wait(these.map(askImageAgain));
    if (ref.mounted) state = state.difference(these);
  }
}

class EpisodePicture extends ConsumerWidget {
  const EpisodePicture({
    super.key,
    required this.image,
    required this.width,
    this.blurred = false,
    this.dimmed = false,
    this.playing = false,
    this.progress,
    this.length,
    this.opens = false,
  });

  final ImageProvider image;
  final double width;
  final bool blurred, dimmed, playing;

  final double? progress;
  final Duration? length;

  final bool opens;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.shiori;
    final c = tokens.color;
    Widget picture = Image(
      image: image,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (context, _, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            ref.read(missingPicturesProvider.notifier).add(image);
          }
        });
        return const SizedBox.shrink();
      },
    );
    if (blurred) {
      picture = ImageFiltered(
        imageFilter: ImageFilter.blur(
          sigmaX: 8,
          sigmaY: 8,
          tileMode: TileMode.clamp,
        ),
        child: picture,
      );
    }
    final drawn = ClipRRect(
      borderRadius: BorderRadius.circular(ShioriShape.cover),
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: c.ink2),
            picture,
            if (dimmed) ColoredBox(color: c.ink1.withValues(alpha: 0.5)),
            if (playing)
              const Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: ShioriScrim.underText,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(ShioriSpace.s4),
                    child: Icon(
                      Symbols.equalizer_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            if (length case final length?)
              PositionedDirectional(
                end: ShioriSpace.s4,
                bottom: progress == null ? ShioriSpace.s4 : ShioriSpace.s8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: ShioriScrim.underText,
                    borderRadius: BorderRadius.circular(ShioriShape.badge),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: ShioriSpace.s4,
                    ),
                    child: Text(
                      clockTime(length),
                      textScaler: MediaQuery.textScalerOf(context)
                          .clamp(maxScaleFactor: 1.1),
                      style: tokens.text.meta.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            if (progress case final progress?)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ShioriProgressBar(value: progress, height: 4),
              ),
          ],
        ),
      ),
    );
    if (!opens || blurred) return drawn;
    void open() => _enlarge(context, unresized(image));
    return Semantics(
      onLongPressHint: context.l10n.picture_enlarge,
      onLongPress: open,
      child: GestureDetector(
        onLongPress: open,
        onSecondaryTap: open,
        child: drawn,
      ),
    );
  }
}

void _enlarge(BuildContext context, ImageProvider image) => showDialog<void>(
  context: context,
  builder: (context) => GestureDetector(
    onTap: () => Navigator.pop(context),
    child: PhotoView(
      imageProvider: image,
      backgroundDecoration: const BoxDecoration(color: Colors.transparent),
      minScale: PhotoViewComputedScale.contained,
      maxScale: PhotoViewComputedScale.contained * 4,
      loadingBuilder: (_, _) => const ShioriLoading(),
    ),
  ),
);
