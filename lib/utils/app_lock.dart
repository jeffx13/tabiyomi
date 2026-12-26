const appLockDelays = <int>[0, 1, 2, 5, 10, appLockOnLaunchOnly];

const appLockOnLaunchOnly = -1;

bool shouldLockOnResume({
  required int delayMinutes,
  required DateTime? backgroundedAt,
  required DateTime now,
}) {
  if (delayMinutes <= 0 || backgroundedAt == null) return false;
  return now.difference(backgroundedAt) >= Duration(minutes: delayMinutes);
}
