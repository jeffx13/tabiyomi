import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/connectivity.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

class ErrorState extends ConsumerStatefulWidget {
  const ErrorState({
    super.key,
    this.who,
    this.message,
    this.advice,
    this.detail,
    this.onRetry,
    this.action,
    this.compact = false,
    this.autofocusRetry,
    this.secondaryLabel,
    this.secondaryIcon,
    this.onSecondary,
    this.more,
  });

  final String? who;

  final String? message;

  final String? advice;

  final Object? detail;

  final VoidCallback? onRetry;

  final Widget? action;

  final bool compact;

  final bool? autofocusRetry;

  final String? secondaryLabel;
  final IconData? secondaryIcon;
  final VoidCallback? onSecondary;

  final Widget? more;

  @override
  ConsumerState<ErrorState> createState() => _ErrorStateState();
}

class _ErrorStateState extends ConsumerState<ErrorState> {
  VoidCallback? _callOff;
  bool _offline = false;
  bool _details = false;

  SourceProblem? get _problem {
    final detail = widget.detail;
    if (detail == null || '$detail'.trim().isEmpty) return null;
    final problem = sourceProblem(detail);
    return problem == SourceProblem.extension ? null : problem;
  }

  @override
  void initState() {
    super.initState();
    if (const {
      SourceProblem.noConnection,
      SourceProblem.siteNotFound,
      SourceProblem.timedOut,
    }.contains(_problem)) {
      _callOff = retryWhenOnline(() {
        setState(() => _offline = false);
        _retry();
      }, waiting: () => setState(() => _offline = true));
    }
  }

  @override
  void dispose() {
    _callOff?.call();
    super.dispose();
  }

  void _retry() {
    ServiceAvailability.forget();
    if (checkOf(widget.detail) case final check?) siteChecks.tryAgain(check);
    widget.onRetry?.call();
  }

  (String, String?) _words(BuildContext context) {
    final l10n = context.l10n;
    if (checkOf(widget.detail) case final check?) {
      return (l10n.site_check_title(siteOf(check)), l10n.site_check_advice);
    }
    if (_offline) {
      return (
        l10n.failed_offline,
        widget.onRetry == null ? null : l10n.failed_offline_advice,
      );
    }
    if (widget.message case final message?) {
      return widget.advice == null
          ? _parted(message)
          : (message, widget.advice);
    }
    return switch (_problem) {
      null => (l10n.something_went_wrong, widget.advice),
      SourceProblem.siteDown ||
      SourceProblem.timedOut ||
      SourceProblem.noConnection ||
      SourceProblem.siteNotFound when widget.who != null => (
        l10n.failed_not_answering(widget.who!),
        widget.advice ?? l10n.failed_not_answering_advice,
      ),
      final problem => (
        problem.text(l10n),
        widget.advice ?? problem.advice(l10n),
      ),
    };
  }

  static (String, String?) _parted(String message) {
    final colon = RegExp('(: |：)').firstMatch(message);
    final head = colon == null ? '' : message.substring(0, colon.start);
    if (colon == null || !(head.contains(' ') || colon[0] == '：')) {
      return (message, null);
    }
    final rest = message.substring(colon.end).trim();
    return rest.isEmpty
        ? (message, null)
        : (head, rest[0].toUpperCase() + rest.substring(1));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final c = tokens.color;
    final ErrorState(
      :action,
      :compact,
      :onRetry,
      :onSecondary,
      :secondaryLabel,
    ) = widget;
    final (title, advice) = _words(context);
    final check = checkOf(widget.detail);
    final autofocus = widget.autofocusRetry ?? isTv;
    final developer = ref.watch(developerModeStateProvider);
    final detail = switch (widget.detail?.toString().trim()) {
      null || '' => null,
      final text when developer => text,
      _ when check != null => null,
      final text => errorToastMessage(text),
    };
    final told = _details || developer;
    final low = isSideways(MediaQuery.sizeOf(context));
    final ways = [
      if (check != null)
        ShioriButton(
          autofocus: autofocus,
          onPressed: () => unawaited(siteChecks.open(check)),
          label: l10n.site_check_open,
        ),
      ?action,
      if (onRetry != null)
        action != null || check != null
            ? ShioriButton.quiet(onPressed: _retry, label: l10n.retry)
            : ShioriButton(
                autofocus: autofocus,
                onPressed: _retry,
                label: l10n.retry,
              ),
      if (check == null && onSecondary != null && secondaryLabel != null)
        ShioriButton.quiet(
          onPressed: onSecondary,
          icon: widget.secondaryIcon,
          label: secondaryLabel,
        ),
      ?widget.more,
      if (detail != null && !told)
        ShioriButton.quiet(
          onPressed: () => setState(() => _details = true),
          label: l10n.details,
        ),
    ];

    final page = Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: ShioriSpace.s24,
          vertical: compact ? ShioriSpace.s16 : ShioriSpace.s32,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: low ? 520 : 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (check == null)
                ShioriFace(
                  ShioriMood.worried,
                  width: tokens.scaled(compact ? 64 : 104),
                )
              else
                Icon(
                  Symbols.shield_person_rounded,
                  size: tokens.scaled(compact ? 40 : 64),
                  color: c.fgMuted,
                ),
              SizedBox(height: compact ? ShioriSpace.s12 : ShioriSpace.s24),
              Text(
                title,
                textAlign: TextAlign.center,
                style: tokens.text.section.copyWith(color: c.fg),
              ),
              if (advice != null) ...[
                const SizedBox(height: ShioriSpace.s8),
                Text(
                  advice,
                  textAlign: TextAlign.center,
                  style: tokens.text.body.copyWith(color: c.fgMuted),
                ),
              ],
              SizedBox(height: compact ? ShioriSpace.s16 : ShioriSpace.s24),
              if (low)
                Wrap(
                  spacing: ShioriSpace.s8,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: ways,
                )
              else
                ...ways,
              if (detail != null && told)
                Padding(
                  padding: const EdgeInsets.only(top: ShioriSpace.s8),
                  child: SelectableText(
                    detail,
                    textAlign: TextAlign.center,
                    style: tokens.text.meta.copyWith(color: c.fgMuted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return AfterSiteCheck(url: check, again: _retry, says: true, child: page);
  }
}
