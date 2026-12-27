import 'package:mangayomi/modules/player/widgets/unified_settings_sheet.dart';
import 'package:mangayomi/utils/measured.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

typedef PanelRoom = EdgeInsetsDirectional;

Future<void> showPicturePanel(
  BuildContext context, {
  required ValueNotifier<PanelRoom> room,
  required Widget child,
}) async {
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: true).context,
  );
  var open = true;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: ShioriMotion.of(context, ShioriMotion.enter),
    transitionBuilder: (context, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
    pageBuilder: (_, _, _) => themes.wrap(
      _PicturePlace(
        onRoom: (taken) {
          if (open) room.value = taken;
        },
        child: child,
      ),
    ),
  );
  open = false;
  room.value = PanelRoom.zero;
}

class _PicturePlace extends StatelessWidget {
  const _PicturePlace({required this.onRoom, required this.child});

  final ValueChanged<PanelRoom> onRoom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final safe = media.viewPadding;
    final keyboard = media.viewInsets.bottom;
    final beside = isDesktop || playerSettingsOpenBeside(context);
    final ltr = Directionality.of(context) == TextDirection.ltr;
    const margin = ShioriSpace.s8;
    final endSafe = ltr ? safe.right : safe.left;
    final foot = keyboard > safe.bottom ? keyboard : safe.bottom;
    final picture = size.width * 9 / 16;
    final tallest = size.height - safe.top - picture - foot - margin * 2;
    final panel = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ShioriShape.sheet),
        border: Border.all(color: context.shiori.color.hairline),
      ),
      child: Material(
        color: context.shiori.color.ink1,
        borderRadius: BorderRadius.circular(ShioriShape.sheet),
        clipBehavior: Clip.antiAlias,
        child: MediaQuery.removePadding(
          context: context,
          removeLeft: true,
          removeRight: true,
          child: child,
        ),
      ),
    );
    return Align(
      alignment: beside
          ? AlignmentDirectional.bottomEnd
          : AlignmentDirectional.bottomCenter,
      child: Measured(
        onSize: (taken) => onRoom(
          beside
              ? PanelRoom.only(end: taken.width)
              : PanelRoom.only(bottom: taken.height),
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            margin,
            margin,
            margin + (beside ? endSafe : 0),
            margin + foot,
          ),
          // One widget for both, or the panel restarts when the device turns
          child: ConstrainedBox(
            constraints: beside
                ? BoxConstraints.tightFor(
                    width: (size.width * 0.4).clamp(300.0, 380.0),
                    height: size.height - safe.top - foot - margin * 2,
                  )
                : BoxConstraints(
                    maxWidth: 560,
                    maxHeight: tallest > 280 ? tallest : 280,
                  ),
            child: panel,
          ),
        ),
      ),
    );
  }
}

class PicturePanel extends StatelessWidget {
  const PicturePanel({
    super.key,
    required this.title,
    this.children = const [],
    this.body,
    this.note,
    this.onBack,
    this.trailing,
  });

  final String title;
  final List<Widget> children;

  final Widget? body;

  final String? note;

  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final back = onBack;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            ShioriSpace.s4,
            ShioriSpace.s4,
            ShioriSpace.s4,
            0,
          ),
          child: Row(
            children: [
              if (back != null)
                IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: back,
                  icon: const BackButtonIcon(),
                )
              else
                const SizedBox(width: ShioriSpace.s12),
              Expanded(
                child: Wrap(
                  spacing: ShioriSpace.s8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: context.shiori.text.section.copyWith(
                          color: context.shiori.color.fg,
                        ),
                      ),
                    ),
                    if (note case final note?)
                      Text(note, style: context.shiori.caption),
                  ],
                ),
              ),
              ?trailing,
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Symbols.close_rounded),
              ),
            ],
          ),
        ),
        if (body case final body?)
          Flexible(child: body)
        else
          Flexible(
            child: SingleChildScrollView(
              key: ValueKey(onBack != null),
              padding: const EdgeInsets.only(bottom: ShioriSpace.s8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
      ],
    );
  }
}
