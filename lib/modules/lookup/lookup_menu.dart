import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class LookupChoice<T> {
  const LookupChoice(
    this.value,
    this.label, {
    this.icon,
    this.about = '',
    this.note = '',
    this.sign,
    this.busy = false,
    this.on = false,
    this.dim = false,
  });

  final T value;
  final String label;

  final IconData? icon;

  final String about;

  final String note;
  final IconData? sign;

  final bool busy;

  final bool on;
  final bool dim;
}

Future<T?> showLookupMenu<T>(
  BuildContext pill,
  List<LookupChoice<T>?> Function() choices, {
  Listenable? changes,
  bool clear = false,
}) {
  final c = pill.shiori.color;
  final navigator = Navigator.of(pill);
  final scaler = MediaQuery.textScalerOf(navigator.context);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final box = pill.findRenderObject()! as RenderBox;
  final at = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  final screen = overlay.size;
  final row = math.max(
    pill.shiori.density.minTarget,
    pill.shiori.scaled(scaler.scale(36)) + 10,
  );
  final width = math.min(
    screen.width - ShioriSpace.s24,
    pill.shiori.scaled(math.min(scaler.scale(288), 400)),
  );
  final now = choices();
  final height = now.fold(0.0, (h, choice) => h + (choice == null ? 1 : row));
  final low = at.center.dy > screen.height / 2;
  final top = clear
      ? low
            ? at.top - height - ShioriSpace.s8
            : at.bottom + ShioriSpace.s8
      : low
      ? at.bottom - height
      : at.top;
  return showMenu<T>(
    context: pill,
    position: RelativeRect.fromLTRB(
      at.left,
      top,
      screen.width - at.right,
      screen.height - top,
    ),
    color: c.ink1,
    surfaceTintColor: Colors.transparent,
    shadowColor: ShioriScrim.shadow,
    elevation: 12,
    clipBehavior: Clip.antiAlias,
    menuPadding: EdgeInsets.zero,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(ShioriShape.card),
      side: BorderSide(color: c.hairline, width: 0.5),
    ),
    constraints: BoxConstraints.tightFor(width: width),
    popUpAnimationStyle: AnimationStyle(
      duration: ShioriMotion.of(pill, ShioriMotion.standard),
    ),
    items: [
      for (final (i, choice) in now.indexed)
        if (choice == null)
          const PopupMenuDivider(height: 1)
        else
          PopupMenuItem<T>(
            value: choice.value,
            height: row,
            padding: EdgeInsets.zero,
            child: changes == null
                ? _ChoiceRow(choice, height: row, width: width)
                : ListenableBuilder(
                    listenable: changes,
                    builder: (context, _) =>
                        _ChoiceRow(choices()[i]!, height: row, width: width),
                  ),
          ),
    ],
  );
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow(this.choice, {required this.height, required this.width});

  final LookupChoice<Object?> choice;
  final double height, width;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final small = tokens.text.meta.copyWith(color: c.fgMuted);
    final end = tokens.scaled(20);
    return Semantics(
      selected: choice.on,
      child: Ink(
        color: choice.on ? c.ink2 : null,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 14),
            child: Row(
              children: [
                if (choice.icon case final icon?) ...[
                  Icon(icon, size: end, color: c.fgMuted),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        choice.label,
                        maxLines: choice.about.isEmpty ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: tokens.text.body.copyWith(
                          color: choice.dim ? c.fgMuted : c.fg,
                          fontWeight: choice.on ? FontWeight.w700 : null,
                          height: 1.2,
                        ),
                      ),
                      if (choice.about.isNotEmpty)
                        Text(
                          choice.about,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                    ],
                  ),
                ),
                if (choice.note.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: width * 0.4),
                    child: Text(
                      choice.note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: small,
                    ),
                  ),
                ],
                if (choice.busy) ...[
                  const SizedBox(width: 8),
                  SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.fgMuted,
                    ),
                  ),
                ],
                if (choice.sign case final sign?) ...[
                  const SizedBox(width: 8),
                  Icon(sign, size: end, color: c.fgMuted),
                ],
                if (choice.on) ...[
                  const SizedBox(width: 8),
                  Icon(Symbols.check_rounded, size: end, color: c.fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
