import 'dart:async';

T withoutWaits<T>(T Function() work) => runZoned(
  work,
  zoneSpecification: ZoneSpecification(
    createTimer: (self, parent, zone, _, run) =>
        parent.createTimer(zone, Duration.zero, run),
  ),
);
