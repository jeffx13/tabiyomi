import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class NoticeLine extends StatelessWidget {
  const NoticeLine({
    super.key,
    required this.said,
    required this.actions,
    this.boxed = false,
  });

  final List<Widget> said;
  final List<Widget> actions;

  final bool boxed;

  @override
  Widget build(BuildContext context) => boxed
      ? Padding(
          padding: const EdgeInsets.fromLTRB(
            ShioriSpace.s16,
            ShioriSpace.s8,
            ShioriSpace.s16,
            0,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.shiori.color.ink2,
              borderRadius: BorderRadius.circular(ShioriShape.card),
            ),
            child: _line(context),
          ),
        )
      : _line(context);

  Widget _line(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: ShioriSpace.s16),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: context.shiori.density.minTarget),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: said,
            ),
          ),
          ...actions,
        ],
      ),
    ),
  );
}
