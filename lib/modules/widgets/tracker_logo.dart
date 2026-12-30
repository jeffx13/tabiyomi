import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/constant.dart';

class TrackerLogo extends StatelessWidget {
  const TrackerLogo({super.key, required this.syncId, this.size = 44})
    : _corner = ShioriShape.cover;

  const TrackerLogo.round({super.key, required this.syncId, required this.size})
    : _corner = ShioriShape.pill;

  final int syncId;
  final double size;
  final double _corner;

  @override
  Widget build(BuildContext context) {
    final side = context.shiori.scaled(size);
    return ClipRRect(
      borderRadius: BorderRadius.circular(_corner),
      child: Container(
        width: side,
        height: side,
        color: trackInfos(syncId).$3,
        padding: EdgeInsets.all(side * 2 / 11),
        child: Image.asset(trackInfos(syncId).$1),
      ),
    );
  }
}
