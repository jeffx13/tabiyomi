import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';

class DetailBanner extends ConsumerWidget {
  final Manga manga;
  final NotifierProvider<Notifier<double>, double> offsetProvider;

  const DetailBanner({
    super.key,
    required this.manga,
    required this.offsetProvider,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Positioned(
      top: 0,
      child: ref.watch(offsetProvider.select((val) => val == 0.0))
          ? Stack(
              children: [
                RetriedCover(
                  resolveCoverImage(manga, ref),
                  width: context.width(1),
                  height: 300,
                  keepsLast: false,
                ),
                Stack(
                  children: [
                    Column(
                      children: [
                        Container(
                          width: context.width(1),
                          height: AppBar().preferredSize.height,
                          color: context.isTablet
                              ? context.shiori.color.ink0
                              : context.shiori.color.ink0.withValues(
                                  alpha: 0.9,
                                ),
                        ),
                        Container(
                          width: context.width(1),
                          height: 465,
                          color: context.isTablet
                              ? context.shiori.color.ink0
                              : context.shiori.color.ink0.withValues(
                                  alpha: 0.9,
                                ),
                        ),
                      ],
                    ),
                    Positioned(
                      bottom: 0,
                      child: Container(
                        width: context.width(1),
                        height: 100,
                        color: context.shiori.color.ink0,
                      ),
                    ),
                  ],
                ),
              ],
            )
          : Container(),
    );
  }
}
