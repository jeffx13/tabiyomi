import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';

/// The generated list is for old Material, material_ui would show English
const appLocalizationsDelegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];
