import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mangayomi/providers/date_format_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

final _dateFormatCache = <String, DateFormat>{};

DateFormat _cachedFormatter(String pattern, String localeTag) =>
    _dateFormatCache.putIfAbsent(
      '$pattern|$localeTag',
      () => pattern == defaultDateFormat
          ? DateFormat.yMd(localeTag)
          : DateFormat(pattern, localeTag),
    );

String dateLocale(BuildContext context) {
  final app = currentLocale(context);
  final device = WidgetsBinding.instance.platformDispatcher.locale;
  return (app.countryCode ?? '').isEmpty &&
          device.languageCode == app.languageCode
      ? device.toLanguageTag()
      : app.toLanguageTag();
}

String longDate(BuildContext context, DateTime date) {
  final locale = dateLocale(context);
  return (date.difference(DateTime.now()).inDays.abs() < 180
          ? DateFormat.MMMMEEEEd(locale)
          : DateFormat.yMMMMEEEEd(locale))
      .format(date);
}

String timeOfDay(BuildContext context, DateTime at) =>
    MaterialLocalizations.of(context)
        .formatTimeOfDay(
          TimeOfDay.fromDateTime(at),
          alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
        )
        .replaceAll(' ', '\u00a0');

String dateFormat(
  String? timestamp, {
  required WidgetRef ref,
  required BuildContext context,
  String? stringDate,
  bool useRelativeTimesTamps = true,
  String dateFormat = "",
}) {
  final l10n = l10nLocalizations(context)!;
  final locale = dateLocale(context);
  final relativeTimestamps = ref.read(relativeTimesTampsStateProvider);
  final dateFrmt = ref.read(dateFormatStateProvider);
  final dateTime = stringDate != null
      ? DateTime.parse(stringDate)
      : DateTime.fromMillisecondsSinceEpoch(int.parse(timestamp!));
  final date = DateTime(dateTime.year, dateTime.month, dateTime.day);
  final now = DateTime.now();
  // UTC, so every day has 24 hours
  final ago = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
  final words = !useRelativeTimesTamps || relativeTimestamps == 0
      ? null
      : switch (ago) {
          0 => l10n.today,
          1 => l10n.yesterday,
          > 1 && < 7 when relativeTimestamps == 2 => l10n.n_days_ago(ago),
          _ => null,
        };
  return words ??
      _cachedFormatter(
        dateFormat.isEmpty ? dateFrmt : dateFormat,
        locale,
      ).format(date);
}

String dateFormatHour(String timestamp, BuildContext context) => timeOfDay(
  context,
  DateTime.fromMillisecondsSinceEpoch(int.parse(timestamp)),
);

String dateWithHour(
  String timestamp, {
  required WidgetRef ref,
  required BuildContext context,
}) =>
    '${dateFormat(timestamp, ref: ref, context: context)} '
    '${dateFormatHour(timestamp, context)}';

const defaultDateFormat = "M/d/y";

List<String> dateFormatsList = [
  defaultDateFormat,
  "MM/dd/yy",
  "dd/MM/yy",
  "yyyy-MM-dd",
  "dd MMM yyyy",
  "MMM dd, yyyy",
];

List<String> relativeTimestampsList(BuildContext context) {
  final l10n = l10nLocalizations(context)!;
  return [
    l10n.off,
    l10n.relative_timestamp_short,
    l10n.relative_timestamp_long,
  ];
}
