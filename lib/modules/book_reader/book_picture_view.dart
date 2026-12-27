import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/book_reader/book_themes.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:photo_view/photo_view.dart';
import 'package:shiori/shiori.dart';

typedef BookImagePlace = ({Offset center, double scale});

void showBookImage(
  BuildContext context,
  Uint8List data,
  BookTheme colors, {
  BookImagePlace? from,
  VoidCallback? onShowInBook,
}) {
  final fade = ShioriMotion.of(context, ShioriMotion.fast);
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: from == null ? fade : Duration.zero,
      reverseTransitionDuration: fade,
      transitionsBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, _, _) => _BookImage(
        data: data,
        colors: colors,
        from: from,
        onShowInBook: onShowInBook,
      ),
    ),
  );
}

class _BookImage extends StatefulWidget {
  const _BookImage({
    required this.data,
    required this.colors,
    this.from,
    this.onShowInBook,
  });

  final Uint8List data;
  final BookTheme colors;
  final BookImagePlace? from;
  final VoidCallback? onShowInBook;

  @override
  State<_BookImage> createState() => _BookImageState();
}

class _BookImageState extends State<_BookImage> {
  late final _controller = PhotoViewController(
    initialPosition: switch (widget.from) {
      final from? =>
        from.center - MediaQuery.sizeOf(context).center(Offset.zero),
      null => Offset.zero,
    },
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return Scaffold(
      backgroundColor: colors.bg,
      body: Stack(
        children: [
          PhotoView(
            controller: _controller,
            imageProvider: MemoryImage(widget.data),
            initialScale: widget.from?.scale,
            minScale: PhotoViewComputedScale.contained,
            maxScale: PhotoViewComputedScale.covered * 4,
            backgroundDecoration: BoxDecoration(color: colors.bg),
            onTapUp: (context, _, _) => Navigator.pop(context),
            errorBuilder: (context, _, _) => Center(
              child: Text(
                context.l10n.image_loading_error,
                style: TextStyle(color: colors.fg),
              ),
            ),
          ),
          SafeArea(
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              icon: Icon(Symbols.close_rounded, color: colors.fg),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          if (widget.onShowInBook case final show?)
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.fg,
                      foregroundColor: colors.bg,
                    ),
                    icon: const Icon(Symbols.menu_book_rounded),
                    label: Text(context.l10n.book_show_in_book),
                    onPressed: show,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
