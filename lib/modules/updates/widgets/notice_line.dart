import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class NoticeLine extends StatelessWidget {
  const NoticeLine({super.key, required this.said, required this.actions});

  final List<Widget> said;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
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
