abstract final class SeriesMemory {
  static Map<String, dynamic>? Function(int series, String kind) read = (
    _,
    _,
  ) => null;
  static void Function(int series, String kind, Map<String, dynamic>? value)
  write = (_, _, _) {};
}
