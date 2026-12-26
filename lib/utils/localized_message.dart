import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

T localizedMessage<T>(T Function(AppLocalizations l10n) message) =>
    message(_ofApp() ?? AppLocalizationsEn());

AppLocalizations? _ofApp() {
  try {
    final context = navigatorKey.currentContext;
    return context == null ? null : l10nLocalizations(context);
  } catch (_) {
    return null;
  }
}
