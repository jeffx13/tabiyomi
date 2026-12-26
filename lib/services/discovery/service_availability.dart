import 'dart:io';

import 'package:http/http.dart' show ClientException;

enum DiscoveryService {
  anilist('AniList'),
  kitsu('Kitsu'),
  mangaUpdates('MangaUpdates');

  const DiscoveryService(this.label);
  final String label;
}

class DiscoveryUnavailable implements Exception {
  DiscoveryUnavailable(this.service, this.reason, {this.retryAfter});

  final DiscoveryService service;
  final String reason;

  final DateTime? retryAfter;

  @override
  String toString() => '${service.label} is unavailable: $reason';
}

class ServiceAvailability {
  ServiceAvailability._();

  static const _cooldown = Duration(minutes: 10);
  static final Map<DiscoveryService, DiscoveryUnavailable> _down = {};

  static DiscoveryUnavailable? outage(DiscoveryService service) {
    final recorded = _down[service];
    if (recorded == null) return null;
    final until = recorded.retryAfter;
    if (until != null && !until.isAfter(DateTime.now())) {
      _down.remove(service);
      return null;
    }
    return recorded;
  }

  static DiscoveryUnavailable markDown(
    DiscoveryService service,
    String reason, {
    Duration? cooldown,
  }) {
    final outage = DiscoveryUnavailable(
      service,
      reason,
      retryAfter: DateTime.now().add(cooldown ?? _cooldown),
    );
    _down[service] = outage;
    return outage;
  }

  static void markUp(DiscoveryService service) => _down.remove(service);

  static void forget() => _down.clear();
}

bool isNetworkFailure(Object error) =>
    error is SocketException ||
    error is HttpException ||
    error is ClientException ||
    error.toString().toLowerCase().contains('failed host lookup');

String? anilistRefusal(int statusCode, Map<String, dynamic>? body) {
  if (statusCode != 403 && statusCode < 500) return null;
  final message = anilistErrorMessage(body);
  if (message != null) return message;
  return statusCode == 403
      ? "refused the request (HTTP 403)"
      : "is having server trouble (HTTP $statusCode)";
}

String? anilistErrorMessage(Map<String, dynamic>? body) {
  final errors = body?["errors"];
  if (errors is! List) return null;
  for (final error in errors) {
    final message = (error is Map ? error["message"] : null) as String?;
    if (message != null && message.trim().isNotEmpty) return message.trim();
  }
  return null;
}
