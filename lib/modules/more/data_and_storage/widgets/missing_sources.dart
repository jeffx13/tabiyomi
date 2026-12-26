import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/services/local_books/open_rules.dart';
import 'package:mangayomi/services/sourceless_titles.dart';

String? missingSourcesNote(AppLocalizations l10n) {
  final names = {for (final group in sourcelessGroups()) group.source};
  if (names.isEmpty) return null;
  return l10n.restore_missing_extensions(
    names.length,
    summarizeNames(names.toList(), shown: 6),
  );
}
