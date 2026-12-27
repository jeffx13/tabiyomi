import 'package:mangayomi/modules/reader_common/widgets/page_color_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/novel_reader/utils/novel_reader_fonts.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_html_content.dart';
import 'package:mangayomi/providers/app_font_family.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:material_ui/material_ui.dart';

typedef NovelTextLook = ({
  int fontSize,
  double lineHeight,
  int padding,
  String? fontFamily,
  bool removeExtraSpacing,
  TextAlign textAlign,
  Color textColor,
  Color backgroundColor,
});

NovelTextLook watchNovelTextLook(WidgetRef ref) {
  final textColor = ref.watch(novelReaderTextColorStateProvider);
  final backgroundColor = ref.watch(novelReaderThemeStateProvider);
  return (
    fontSize: ref.watch(novelFontSizeStateProvider),
    lineHeight: ref.watch(novelReaderLineHeightStateProvider),
    padding: ref.watch(novelReaderPaddingStateProvider),
    fontFamily:
        resolveNovelFontFamily(ref.watch(novelFontFamilyStateProvider)) ??
        ref.watch(appFontFamilyProvider.select((t) => t.$2)),
    removeExtraSpacing: ref.watch(
      novelRemoveExtraParagraphSpacingStateProvider,
    ),
    textAlign: getNovelTextAlign(ref.watch(novelTextAlignStateProvider)),
    textColor: parsePageColor(textColor, fallback: Colors.white),
    backgroundColor: parsePageColor(
      backgroundColor,
      // shiori: the book's own styles, set against whatever page colour the reader chose
      fallback: const Color(0xFF292832),
    ),
  );
}
