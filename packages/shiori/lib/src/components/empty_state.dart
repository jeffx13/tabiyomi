import 'package:material_ui/material_ui.dart';

import '../tokens.dart';
import 'button.dart';
import 'face.dart';

class ShioriEmptyState extends StatelessWidget {
  const ShioriEmptyState({
    super.key,
    required this.mood,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.thirdLabel,
    this.onThird,
    this.compact = false,
  });

  final ShioriMood mood;
  final String title;

  final String? message;

  final String? actionLabel;
  final VoidCallback? onAction;

  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  final String? thirdLabel;
  final VoidCallback? onThird;

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: ShioriSpace.s24,
          vertical: compact ? ShioriSpace.s16 : ShioriSpace.s32,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ShioriFace(mood, width: tokens.scaled(compact ? 64 : 104)),
              SizedBox(height: compact ? ShioriSpace.s12 : ShioriSpace.s24),
              Text(
                title,
                textAlign: TextAlign.center,
                style: tokens.text.section.copyWith(color: c.fg),
              ),
              if (message != null) ...[
                const SizedBox(height: ShioriSpace.s8),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: tokens.text.body.copyWith(color: c.fgMuted),
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                SizedBox(height: compact ? ShioriSpace.s16 : ShioriSpace.s24),
                ShioriButton(
                  label: actionLabel!,
                  maxLines: 2,
                  onPressed: onAction,
                ),
              ],
              if (secondaryLabel != null && onSecondary != null) ...[
                const SizedBox(height: ShioriSpace.s8),
                ShioriButton.quiet(
                  label: secondaryLabel!,
                  maxLines: 2,
                  onPressed: onSecondary,
                ),
              ],
              if (thirdLabel != null && onThird != null)
                ShioriButton.quiet(
                  label: thirdLabel!,
                  maxLines: 2,
                  onPressed: onThird,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
