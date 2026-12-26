import 'package:flutter/services.dart';
import 'package:mangayomi/utils/platform_utils.dart';

typedef NotificationButton = ({String id, String title});

abstract final class NewChapterNotifications {
  static const channel = MethodChannel('com.kodjodevf.mangayomi.notifications');

  static bool get isSupported => isMobile && !isTv;

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (!isSupported) return null;
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } catch (_) {
      return null;
    }
  }

  /// Don't open the database while a background engine has it
  static Future<void> idle() => _call('idle');

  static Future<bool> authorize() async =>
      await _call<bool>('authorize') ?? false;

  static Future<String?> blocked() => _call<String>('blocked');

  static Future<void> post({
    required String channel,
    required String title,
    required String body,
    required String link,
    required int badge,
    String? image,
    String category = '',
    List<NotificationButton> buttons = const [],
    List<int> chapters = const [],
    String? read,
  }) => _call('post', {
    'channel': channel,
    'title': title,
    'body': body,
    'link': link,
    'badge': badge,
    'image': image,
    'category': category,
    'actions': [
      for (final button in buttons) {'id': button.id, 'title': button.title},
    ],
    'chapters': chapters,
    'read': read,
  });

  static Future<void> setBadge(int count) => _call('badge', count);

  static Future<void> withdraw() => _call('withdraw');

  static Future<void> schedule(bool on) => _call('schedule', on);

  static Future<void> openSettings() => _call('openSettings');
}
