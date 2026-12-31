import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/image_bytes.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/modules/title/widgets/tracker_search_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/saved_photos.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/manga_cover_actions.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

void showMangaCoverViewer(
  BuildContext context, {
  required Manga manga,
  required ImageProvider imageProvider,
}) {
  showDialog(
    context: context,
    builder: (context) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            _PullDownToClose(
              builder: (zoom) => GestureDetector(
                onTap: () => Navigator.pop(context),
                child: PhotoViewGallery.builder(
                  backgroundDecoration: const BoxDecoration(
                    color: Colors.transparent,
                  ),
                  itemCount: 1,
                  builder: (context, index) {
                    return PhotoViewGalleryPageOptions(
                      imageProvider: imageProvider,
                      minScale: PhotoViewComputedScale.contained,
                      maxScale: 2.0,
                      scaleStateController: zoom,
                    );
                  },
                  loadingBuilder: (context, event) {
                    return const ShioriLoading();
                  },
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              right: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: ShioriSpace.s8,
                        ),
                        child: StreamBuilder(
                          stream: trackRepository.watchAllWithSyncId(),
                          builder: (context, snapshot) {
                            final entries = [
                              for (final e
                                  in snapshot.data ?? <TrackPreference>[])
                                if (e.syncId != TrackerProviders.local.syncId)
                                  e,
                            ];
                            if (entries.isEmpty) {
                              return Container();
                            }
                            return Column(
                              children: entries
                                  .map(
                                    (e) => Padding(
                                      padding: const EdgeInsets.all(
                                        ShioriSpace.s8,
                                      ),
                                      child: MaterialButton(
                                        padding: const EdgeInsets.all(0),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            ShioriShape.card,
                                          ),
                                        ),
                                        onPressed: () async {
                                          final trackSearch =
                                              await trackersSearchDraggableMenu(
                                                context,
                                                itemType: manga.itemType,
                                                track: Track(
                                                  status:
                                                      TrackStatus.planToRead,
                                                  syncId: e.syncId!,
                                                  title: manga.name!,
                                                ),
                                              );
                                          if (trackSearch != null) {
                                            unawaited(
                                              mangaRepository.setCover(
                                                manga.id!,
                                                url: trackSearch.coverUrl,
                                              ),
                                            );
                                            if (context.mounted) {
                                              Navigator.pop(context);
                                              botToast(
                                                context.l10n.cover_updated,
                                                second: 3,
                                              );
                                            }
                                          }
                                        },
                                        child: Tooltip(
                                          message: trackInfos(e.syncId!).$2,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    ShioriShape.card,
                                                  ),
                                              color: trackInfos(e.syncId!).$3,
                                            ),
                                            width: 45,
                                            height: 50,
                                            child: Image.asset(
                                              trackInfos(e.syncId!).$1,
                                              height: 30,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: context.width(1),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _Bar(
                          child: IconButton(
                            tooltip: MaterialLocalizations.of(context)
                                .closeButtonTooltip,
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Symbols.close_rounded),
                          ),
                        ),
                        _Bar(
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: context.l10n.share,
                                onPressed: () async {
                                  final l10n = context.l10n;
                                  final bytes = await imageProvider.getBytes(
                                    context,
                                  );
                                  if (bytes == null) {
                                    botToast(
                                      l10n.cover_share_failed,
                                      second: 3,
                                      tone: ShioriToastTone.error,
                                    );
                                    return;
                                  }
                                  if (!context.mounted) return;
                                  await sharePicture(
                                    context,
                                    bytes,
                                    manga.name ?? 'cover',
                                  );
                                },
                                icon: const Icon(Symbols.share_rounded),
                              ),
                              IconButton(
                                tooltip: context.l10n.save,
                                onPressed: () async {
                                  final l10n = context.l10n;
                                  final bytes = await imageProvider.getBytes(
                                    context,
                                  );
                                  if (bytes == null) {
                                    botToast(
                                      l10n.picture_not_saved,
                                      second: 3,
                                      tone: ShioriToastTone.error,
                                    );
                                    return;
                                  }
                                  await savePicture(
                                    bytes,
                                    manga.name ?? 'cover',
                                  );
                                },
                                icon: const Icon(Symbols.save_rounded),
                              ),
                              ShioriMenuButton(
                                icon: Symbols.edit_rounded,
                                tooltip: context.l10n.edit,
                                items: [
                                  ShioriMenuItem(
                                    label: context.l10n.edit,
                                    icon: Symbols.image_rounded,
                                    onSelected: () async {
                                      final file = await FilePicker.pickFile(
                                        type: FileType.image,
                                        linuxOptions: const LinuxOptions(
                                          lockParentWindow: true,
                                        ),
                                      );
                                      if (file?.path == null ||
                                          !context.mounted) {
                                        return;
                                      }
                                      final bytes = await File(file!.path!)
                                          .readAsBytes();
                                      if (!context.mounted) return;
                                      await applyMangaCover(
                                        context,
                                        manga,
                                        bytes,
                                      );
                                      if (context.mounted) {
                                        Navigator.pop(context);
                                      }
                                    },
                                  ),
                                  if (manga.hasOwnCover)
                                    ShioriMenuItem(
                                      label: context.l10n.delete,
                                      icon: Symbols.delete_rounded,
                                      destructive: true,
                                      onSelected: () {
                                        final l10n = context.l10n;
                                        final image = manga.customCoverImage;
                                        final stamp = manga.coverStamp;
                                        final fromTracker =
                                            manga.customCoverFromTracker;
                                        unawaited(
                                          mangaRepository.setCover(manga.id!),
                                        );
                                        botToast(
                                          l10n.cover_removed,
                                          second: 6,
                                          actions: [
                                            ShioriToastAction(
                                              l10n.undo,
                                              () => mangaRepository.setCover(
                                                manga.id!,
                                                image: image,
                                                url: fromTracker,
                                                stamp: stamp,
                                              ),
                                            ),
                                          ],
                                        );
                                        Navigator.pop(context);
                                      },
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(ShioriSpace.s8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ShioriShape.sheet),
        color: context.shiori.color.ink1,
      ),
      child: child,
    ),
  );
}

class _PullDownToClose extends StatefulWidget {
  const _PullDownToClose({required this.builder});

  final Widget Function(PhotoViewScaleStateController zoom) builder;

  @override
  State<_PullDownToClose> createState() => _PullDownToCloseState();
}

class _PullDownToCloseState extends State<_PullDownToClose> {
  static const _away = ShioriSpace.s48 + ShioriSpace.s24, _flick = 700.0;

  final _zoom = PhotoViewScaleStateController();
  Offset _pull = Offset.zero;

  Offset? _from;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _letGo(double speed) {
    if (speed > _flick || _pull.dy > _away && speed > -_flick) {
      Navigator.pop(context);
    } else {
      setState(() => _pull = Offset.zero);
    }
    _from = null;
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final still = ShioriMotion.reducedOf(context);
    return RawGestureDetector(
      gestures: {
        _PullDown: GestureRecognizerFactoryWithHandlers<_PullDown>(
          _PullDown.new,
          (pull) => pull
            ..zoomed = (() => _zoom.scaleState != PhotoViewScaleState.initial)
            ..pulling = (() => _from != null)
            ..onStart = ((details) =>
                setState(() => _from = details.globalPosition))
            ..onUpdate = (details) {
              final by = details.globalPosition - _from!;
              setState(() => _pull = Offset(by.dx, math.max(0, by.dy)));
            }
            ..onEnd = ((details) => _letGo(details.velocity.pixelsPerSecond.dy))
            ..onCancel = () {
              if (_from != null) _letGo(0);
            },
        ),
      },
      child: TweenAnimationBuilder<Offset>(
        tween: Tween(end: _pull),
        duration: _from != null
            ? Duration.zero
            : ShioriMotion.of(context, ShioriMotion.standard),
        curve: ShioriMotion.standardCurve,
        builder: (context, pull, child) {
          final far = (pull.dy / height).clamp(0.0, 1.0);
          return Transform.translate(
            offset: pull,
            child: Transform.scale(
              scale: still ? 1 : 1 - far / 2,
              child: Opacity(opacity: 1 - far, child: child),
            ),
          );
        },
        child: widget.builder(_zoom),
      ),
    );
  }
}

class _PullDown extends VerticalDragGestureRecognizer {
  late bool Function() zoomed, pulling;
  final _fingers = <int>{};

  @override
  bool isPointerAllowed(PointerEvent event) =>
      !zoomed() && !pulling() && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _fingers.add(event.pointer);
    if (_fingers.length > 1) resolve(GestureDisposition.rejected);
  }

  @override
  void stopTrackingPointer(int pointer) {
    _fingers.remove(pointer);
    super.stopTrackingPointer(pointer);
  }
}
