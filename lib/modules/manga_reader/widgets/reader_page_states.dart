import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_interactive_region.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/page_load_error.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/retry_when_online.dart';

class ReaderPageLoading extends StatelessWidget {
  const ReaderPageLoading({
    super.key,
    required this.progress,
    this.delay = defaultDelay,
  });

  final double progress;

  final Duration delay;

  static const defaultDelay = Duration(milliseconds: 250);

  @override
  Widget build(BuildContext context) =>
      _ShownAfter(delay, child: _ring(context));

  Widget _ring(BuildContext context) {
    final tokens = context.shiori;
    final known = progress > 0 && progress.isFinite;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: ShioriSpace.s12,
        children: [
          SizedBox.square(
            dimension: tokens.scaled(36),
            child: TweenAnimationBuilder<double>(
              duration: ShioriMotion.of(context, ShioriMotion.standard),
              curve: ShioriMotion.standardCurve,
              tween: Tween(end: known ? progress.clamp(0.0, 1.0) : 0),
              builder: (context, value, _) => CircularProgressIndicator(
                value: known ? value : null,
                strokeWidth: 3.5,
                strokeCap: StrokeCap.round,
                color: tokens.color.accent,
                backgroundColor: known ? ShioriScrim.underText : null,
              ),
            ),
          ),
          if (known) ShioriOverlayLabel('${(progress * 100).round()}%'),
        ],
      ),
    );
  }
}

class NextChapterLoading extends StatelessWidget {
  const NextChapterLoading({super.key});

  @override
  Widget build(BuildContext context) => _ShownAfter(
    ReaderPageLoading.defaultDelay,
    child: IgnorePointer(
      child: Semantics(
        liveRegion: true,
        child: ShioriOverlayLabel(
          '${context.l10n.next_chapter} · ${context.l10n.loading}',
        ),
      ),
    ),
  );
}

class _ShownAfter extends StatefulWidget {
  const _ShownAfter(this.delay, {required this.child});

  final Duration delay;
  final Widget child;

  @override
  State<_ShownAfter> createState() => _ShownAfterState();
}

class _ShownAfterState extends State<_ShownAfter> {
  late bool _shown = widget.delay == Duration.zero;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!_shown) {
      _timer = Timer(widget.delay, () {
        if (mounted) setState(() => _shown = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _shown ? widget.child : const SizedBox.shrink();
}

class ReaderPageRecovery extends InheritedWidget {
  const ReaderPageRecovery({
    super.key,
    required this.recover,
    required this.retry,
    required this.reload,
    required super.child,
  });

  final Future<bool> Function(
    UChapDataPreload page,
    PageLoadError error,
    String? url,
  )
  recover;

  final void Function(UChapDataPreload page) retry;

  final void Function(UChapDataPreload page)? reload;

  static ReaderPageRecovery? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ReaderPageRecovery>();

  @override
  bool updateShouldNotify(ReaderPageRecovery oldWidget) => false;
}

class ReaderPageError extends StatelessWidget {
  const ReaderPageError({super.key, required this.page, required this.onRetry});

  final UChapDataPreload page;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final l10n = context.l10n;
    final recovery = ReaderPageRecovery.maybeOf(context);
    final reload = page.retried ? recovery?.reload : null;
    final check = hasWebView ? page.failure?.check : null;
    void retry() {
      page.retried = true;
      recovery == null ? onRetry() : recovery.retry(page);
    }

    final reason = switch (page.failure?.reason) {
      _ when check != null => l10n.site_check_advice,
      PageFailure.noConnection => l10n.page_error_no_connection,
      PageFailure.busy => l10n.page_error_busy,
      PageFailure.notFound => l10n.page_error_not_found,
      PageFailure.other || null => null,
    };
    final card = Center(
      child: Padding(
        padding: const EdgeInsets.all(ShioriSpace.s16),
        child: Material(
          color: tokens.color.ink1.withValues(alpha: Alphas.chrome),
          borderRadius: BorderRadius.circular(ShioriShape.card),
          child: Padding(
            padding: const EdgeInsets.all(ShioriSpace.s16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: ShioriSpace.s12,
              children: [
                Icon(
                  check == null
                      ? Symbols.broken_image_rounded
                      : Symbols.shield_person_rounded,
                  size: tokens.scaled(32),
                  color: tokens.color.fgMuted,
                ),
                Text(
                  check == null
                      ? l10n.image_loading_error
                      : l10n.site_check_title(siteOf(check)),
                  textAlign: TextAlign.center,
                  style: tokens.text.body.copyWith(color: tokens.color.fg),
                ),
                if (reason != null)
                  Text(
                    reason,
                    textAlign: TextAlign.center,
                    style: tokens.text.body.copyWith(
                      color: tokens.color.fgMuted,
                    ),
                  ),
                ReaderInteractiveRegion(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: ShioriSpace.s8,
                    children: [
                      if (check == null)
                        ShioriButton(
                          icon: Symbols.refresh_rounded,
                          label: l10n.retry,
                          onPressed: retry,
                        )
                      else ...[
                        ShioriButton(
                          label: l10n.site_check_open,
                          onPressed: () => unawaited(siteChecks.open(check)),
                        ),
                        ShioriButton.quiet(
                          label: l10n.retry,
                          onPressed: () {
                            siteChecks.tryAgain(check);
                            retry();
                          },
                        ),
                      ],
                      if (reload != null)
                        ShioriButton.quiet(
                          label: l10n.reload_chapter,
                          onPressed: () => reload(page),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return AfterSiteCheck(
      url: check,
      again: retry,
      says: true,
      child: RetryWhenOnline(onRetry: retry, child: card),
    );
  }
}
