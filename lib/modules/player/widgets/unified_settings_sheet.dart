import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import 'package:mangayomi/modules/player/widgets/settings/settings_drilldown.dart';

export 'package:mangayomi/modules/player/widgets/settings/settings_drilldown.dart';
export 'package:mangayomi/modules/player/widgets/settings/settings_rows.dart';

class UnifiedSettingsSheet extends StatelessWidget {
  final String title;
  final List<DrilldownSection> entries;
  final Object? opened;

  const UnifiedSettingsSheet({
    super.key,
    required this.title,
    required this.entries,
    this.opened,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: context.shiori.color.ink1,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(ShioriShape.sheet),
          ),
        ),
        child: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: ShioriSpace.s12),
              Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: context.shiori.color.fgMuted.withValues(alpha: 0.40),
                  borderRadius: BorderRadius.circular(ShioriShape.pill),
                ),
              ),
              const SizedBox(height: ShioriSpace.s8),
              SettingsDrilldown(
                title: title,
                entries: entries,
                opened: opened,
                headlessHome: true,
                onClose: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool playerSettingsOpenBeside(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width > size.height && size.width >= 600;
}

Future<T?> showUnifiedPlayerSettings<T>(
  BuildContext context, {
  required String title,
  required List<DrilldownSection> entries,
  Object? opened,
}) {
  if (playerSettingsOpenBeside(context)) {
    final size = MediaQuery.sizeOf(context);
    final width = (size.width * 0.42).clamp(340.0, 440.0);
    final themes = InheritedTheme.capture(
      from: context,
      to: Navigator.of(context, rootNavigator: true).context,
    );
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: ShioriMotion.of(context, ShioriMotion.enter),
      transitionBuilder: (context, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
          CurvedAnimation(parent: animation, curve: ShioriMotion.enterCurve),
        ),
        child: child,
      ),
      pageBuilder: (_, _, _) => themes.wrap(
        Builder(
          builder: (dialogContext) {
            final fromRight =
                Directionality.of(dialogContext) == TextDirection.ltr;
            return Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(dialogContext).bottom,
                ),
                child: SizedBox(
                  width: width,
                  height: double.infinity,
                  child: Material(
                    color: dialogContext.shiori.color.ink1,
                    borderRadius: const BorderRadiusDirectional.horizontal(
                      start: Radius.circular(ShioriShape.sheet),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: MediaQuery.removePadding(
                      context: dialogContext,
                      removeLeft: fromRight,
                      removeRight: !fromRight,
                      child: SafeArea(
                        bottom: false,
                        child: SettingsDrilldown(
                          title: title,
                          entries: entries,
                          opened: opened,
                          pickReturnsHome: true,
                          maxBodyHeight:
                              MediaQuery.sizeOf(dialogContext).height -
                              MediaQuery.paddingOf(dialogContext).top -
                              MediaQuery.viewInsetsOf(dialogContext).bottom -
                              ShioriSpace.s48 -
                              ShioriSpace.s16,
                          onClose: () => Navigator.pop(dialogContext),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) =>
        UnifiedSettingsSheet(title: title, entries: entries, opened: opened),
  );
}

Future<void> showDesktopPlayerSettingsMenu(
  BuildContext anchor, {
  required String title,
  required List<DrilldownSection> entries,
  Object? opened,
}) {
  final navigator = Navigator.of(anchor);
  final overlay = navigator.overlay!.context.findRenderObject() as RenderBox;
  final renderObject = anchor.findRenderObject();
  final button = renderObject is RenderBox ? renderObject : null;

  final RelativeRect position;
  if (button != null &&
      button.attached &&
      button.hasSize &&
      button.size != overlay.size) {
    position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(Offset.zero, ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );
  } else {
    final right = 16.0;
    final bottom = 64.0;
    position = RelativeRect.fromLTRB(
      overlay.size.width - right - 40,
      overlay.size.height - bottom - 40,
      right,
      bottom,
    );
  }
  return showMenu<void>(
    context: anchor,
    position: position,
    color: anchor.shiori.color.ink2,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(ShioriShape.card),
    ),
    menuPadding: EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 300, maxWidth: 360),
    items: [
      _WholeMenu(
        Builder(
          builder: (menuContext) => SettingsDrilldown(
            title: title,
            entries: entries,
            opened: opened,
            onClose: () {
              if (menuContext.mounted) {
                Navigator.of(menuContext).pop();
              } else if (navigator.mounted) {
                navigator.pop();
              }
            },
          ),
        ),
      ),
    ],
  );
}

/// A disabled PopupMenuItem greys the content and adds side padding
class _WholeMenu extends PopupMenuEntry<void> {
  const _WholeMenu(this.child);

  final Widget child;

  @override
  double get height => kMinInteractiveDimension;

  @override
  bool represents(void value) => false;

  @override
  State<_WholeMenu> createState() => _WholeMenuState();
}

class _WholeMenuState extends State<_WholeMenu> {
  @override
  Widget build(BuildContext context) => widget.child;
}
