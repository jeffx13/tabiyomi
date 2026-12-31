enum ChapterLock {
  membership,
  purchase,

  other;

  static ChapterLock? of(Object? said) => switch (said) {
    null || false || '' => null,
    'membership' => membership,
    'purchase' => purchase,
    _ => other,
  };
}
