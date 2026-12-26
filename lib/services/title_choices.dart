typedef TitleChoice = ({String data, int at});

class TitleChoices {
  const TitleChoices({required this.changedSince, required this.take});

  final Map<int, TitleChoice> Function(int since) changedSince;

  final void Function(int mangaId, String data, int at) take;

  static TitleChoices? store;
}
