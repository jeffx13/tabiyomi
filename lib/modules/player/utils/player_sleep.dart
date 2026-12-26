import 'package:mangayomi/utils/sleep_timer.dart';

final playerSleep = SleepTimer()..clock = () => playerClock();

DateTime Function() playerClock = DateTime.now;
