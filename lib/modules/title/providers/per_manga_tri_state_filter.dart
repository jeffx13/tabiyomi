// `on Notifier<int>` breaks the generated family's build() override check
mixin PerMangaTriStateFilter<T> {
  int get mangaId;
  int get state;
  set state(int value);

  List<T> currentList();

  int mangaIdOf(T entry);
  int typeOf(T entry);
  T create(int mangaId, int type);

  void persist(List<T> updated);

  int getType() {
    for (final entry in currentList()) {
      if (mangaIdOf(entry) == mangaId) return typeOf(entry);
    }
    return 0;
  }

  void setType(int type) {
    final updated = [
      for (final entry in currentList())
        if (mangaIdOf(entry) != mangaId) entry,
      if (type != 0) create(mangaId, type),
    ];
    persist(updated);
    state = type;
  }

  void update() {
    if (state == 0) {
      setType(1);
    } else if (state == 1) {
      setType(2);
    } else {
      setType(0);
    }
  }
}
