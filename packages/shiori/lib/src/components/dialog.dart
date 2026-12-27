import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:material_ui/material_ui.dart';

import '../tokens.dart';
import 'button.dart';

Future<bool> showShioriConfirm(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => ShioriDialog(
      title: title,
      content: message == null ? null : Text(message),
      actions: [
        ShioriButton.quiet(
          label:
              cancelLabel ??
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
          maxLines: 2,
          onPressed: () => Navigator.pop(dialogContext, false),
        ),
        ShioriButton(
          label: confirmLabel,
          destructive: destructive,
          maxLines: 2,
          onPressed: () => Navigator.pop(dialogContext, true),
        ),
      ],
    ),
  );
  return result ?? false;
}

class ShioriDialog extends StatelessWidget {
  const ShioriDialog({
    super.key,
    required this.title,
    this.content,
    this.actions = const [],
  });

  final String title;
  final Widget? content;

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return AlertDialog(
      scrollable: true,
      backgroundColor: tokens.color.ink1,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ShioriShape.sheet),
      ),
      title: Text(
        title,
        style: tokens.text.section.copyWith(color: tokens.color.fg),
      ),
      content: content == null
          ? null
          : _UnmeasuredHeight(
              child: DefaultTextStyle.merge(
                style: tokens.text.body.copyWith(color: tokens.color.fgMuted),
                child: ListTileTheme.merge(
                  contentPadding: EdgeInsets.zero,
                  child: content!,
                ),
              ),
            ),
      actionsPadding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        0,
        ShioriSpace.s16,
        ShioriSpace.s16,
      ),
      actionsOverflowButtonSpacing: ShioriSpace.s8,
      actions: actions,
    );
  }
}

/// AlertDialog asks for intrinsic height, lists throw on that in debug
class _UnmeasuredHeight extends SingleChildRenderObjectWidget {
  const _UnmeasuredHeight({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderUnmeasuredHeight();
}

class _RenderUnmeasuredHeight extends RenderProxyBox {
  @override
  double computeMinIntrinsicHeight(double width) => 0;

  @override
  double computeMaxIntrinsicHeight(double width) => 0;
}
