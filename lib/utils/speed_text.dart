String speedText(double speed) {
  final short = speed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '$short×';
}
