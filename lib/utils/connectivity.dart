import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

Future<bool> isOffline() async {
  try {
    final links = await Connectivity().checkConnectivity();
    return links.contains(ConnectivityResult.none);
  } catch (_) {
    return false;
  }
}

Future<bool> onMobileData() async {
  try {
    final links = await Connectivity().checkConnectivity();
    return !isUnmetered(links) &&
        (links.contains(ConnectivityResult.mobile) ||
            links.contains(ConnectivityResult.satellite));
  } catch (_) {
    return false;
  }
}

Stream<void> get connectionBack => Connectivity().onConnectivityChanged.where(
  (links) => !links.contains(ConnectivityResult.none),
);

void Function() retryWhenOnline(
  void Function() retry, {
  void Function()? waiting,
}) {
  StreamSubscription<List<ConnectivityResult>>? links;
  var off = false;
  unawaited(() async {
    if (!await isOffline() || off) return;
    waiting?.call();
    links = Connectivity().onConnectivityChanged.listen((now) {
      if (now.contains(ConnectivityResult.none)) return;
      unawaited(links?.cancel());
      links = null;
      retry();
    }, onError: (Object _) {});
  }());
  return () {
    off = true;
    unawaited(links?.cancel());
  };
}

bool isUnmetered(List<ConnectivityResult> connectivity) =>
    connectivity.contains(ConnectivityResult.wifi) ||
    connectivity.contains(ConnectivityResult.ethernet);
