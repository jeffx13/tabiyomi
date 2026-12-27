import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/accent_from_covers_state_provider.dart';
import 'package:mangayomi/providers/theme_provider.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/cover_color.dart';

final _colors = <Object, Color?>{};

class CoverTheme extends ConsumerStatefulWidget {
  const CoverTheme({super.key, required this.manga, required this.child});

  final Manga manga;
  final Widget child;

  @override
  ConsumerState<CoverTheme> createState() => _CoverThemeState();
}

class _CoverThemeState extends ConsumerState<CoverTheme> {
  Object? _cover;
  Color? _color;

  bool _atOnce = false;

  void _follow(Manga manga) {
    final custom = manga.customCoverImage;
    final url = manga.coverUrl;
    if (custom == null && url.isEmpty) {
      _cover = _color = null;
      return;
    }
    final image = resolveCoverImage(manga, ref);
    final cover = (manga.id, custom?.length, custom == null ? url : null);
    if (cover == _cover) return;
    _cover = cover;
    if (_colors.containsKey(cover)) {
      _color = _colors[cover];
    } else {
      // A cached image answers at once, maybe during build
      scheduleMicrotask(() => _read(image, cover));
    }
  }

  void _read(ImageProvider image, Object cover) {
    final stream = image.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) async {
        stream.removeListener(listener);
        try {
          final bytes = await info.image.toByteData();
          if (bytes != null) {
            _show(
              cover,
              _colors[cover] = dominantColor(bytes.buffer.asUint8List()),
            );
          }
        } finally {
          info.dispose();
        }
      },
      onError: (_, _) {
        stream.removeListener(listener);
        _show(cover, null);
      },
    );
    stream.addListener(listener);
  }

  void _show(Object cover, Color? color) {
    if (mounted && cover == _cover && color != _color) {
      setState(() {
        _color = color;
        _atOnce = !(ModalRoute.of(context)?.animation?.isCompleted ?? true);
      });
    }
  }

  ThemeData _accented(ThemeData app, Color color) {
    final theme = ref.watch(accentThemeProvider((app.brightness, color)));
    return ThemeData.localize(
      theme.copyWith(platform: app.platform),
      theme.typography.geometryThemeFor(
        MaterialLocalizations.of(context).scriptCategory,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(accentFromCoversStateProvider)) {
      _follow(widget.manga);
    } else {
      _cover = _color = null;
    }
    final app = Theme.of(context);
    final color = _color;
    return AnimatedTheme(
      data: color == null ? app : _accented(app, color),
      duration: _atOnce || ShioriMotion.stillOf(context)
          ? Duration.zero
          : ShioriMotion.standard,
      child: widget.child,
    );
  }
}
