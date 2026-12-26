import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

List<Widget> dialogCancelConfirmActions({
  required BuildContext dialogContext,
  required String confirmLabel,
  Color? confirmColor,
  VoidCallback? onCancel,
  VoidCallback? onConfirm,
}) {
  final l10n = dialogContext.l10n;
  return [
    ShioriButton.quiet(
      label: l10n.cancel,
      onPressed: onCancel ?? () => Navigator.pop(dialogContext, false),
    ),
    ShioriButton(
      label: confirmLabel,
      destructive: confirmColor != null,
      onPressed: onConfirm ?? () => Navigator.pop(dialogContext, true),
    ),
  ];
}

Future<bool?> confirmSyncAfterRestore(
  BuildContext context, {
  required bool syncOn,
  required bool replace,
}) {
  final l10n = context.l10n;
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return PopScope(
        canPop: false,
        child: ShioriDialog(
          title: syncOn
              ? l10n.restore_sync_question_title
              : l10n.restore_sync_disabled_question_title,
          content: Text(
            !syncOn
                ? l10n.restore_sync_disabled_question_message
                : replace
                ? l10n.restore_sync_question_message_replace
                : l10n.restore_sync_question_message_merge,
          ),
          actions: [
            ShioriButton.quiet(
              label: syncOn
                  ? l10n.restore_sync_question_skip
                  : l10n.restore_sync_question_keep_disabled,
              onPressed: () => Navigator.pop(dialogContext, false),
            ),
            ShioriButton(
              label: syncOn
                  ? l10n.restore_sync_question_confirm
                  : l10n.restore_sync_question_reenable,
              onPressed: () => Navigator.pop(dialogContext, true),
            ),
          ],
        ),
      );
    },
  );
}

/// Remove only this route, another page may have opened over it
VoidCallback showBusyDialog(
  BuildContext context,
  String message, {
  VoidCallback? onCancel,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final box = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    builder: (dialogContext) => PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: dialogContext.shiori.color.ink1,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ShioriShape.sheet),
        ),
        content: Row(
          spacing: ShioriSpace.s16,
          children: [
            const ShioriLoading.inline(),
            Expanded(
              child: Text(
                message,
                style: dialogContext.shiori.text.body.copyWith(
                  color: dialogContext.shiori.color.fg,
                ),
              ),
            ),
          ],
        ),
        contentPadding: const EdgeInsets.all(ShioriSpace.s24),
        actions: onCancel == null
            ? null
            : [
                ShioriButton.quiet(
                  label: dialogContext.l10n.cancel,
                  onPressed: onCancel,
                ),
              ],
      ),
    ),
  );
  navigator.push(box);
  return () {
    if (box.isCurrent) {
      navigator.pop();
    } else if (box.isActive) {
      navigator.removeRoute(box);
    }
  };
}

Future<void> showLogOutDialog(
  BuildContext context, {
  required String serviceName,
  required VoidCallback onLogOut,
}) async {
  final l10n = context.l10n;
  final confirmed = await showShioriConfirm(
    context,
    title: l10n.log_out_from(serviceName),
    confirmLabel: l10n.log_out,
    destructive: true,
  );
  if (confirmed) onLogOut();
}
