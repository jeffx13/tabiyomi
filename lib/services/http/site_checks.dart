import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

String siteOf(String url) =>
    Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), '');

final siteChecks = SiteChecks();

typedef _Waiting = ({VoidCallback again, bool? page});

class _Check {
  _Check(this.url);

  final String url;

  final waiting = <Object, _Waiting>{};

  var untold = false;

  var mayTry = false;

  int get titles => waiting.keys.whereType<int>().length;
  bool get onPage => waiting.values.any((w) => w.page ?? false);
  bool get wantsMessage =>
      !onPage && (untold || waiting.values.any((w) => w.page == null));
}

class SiteChecks {
  final _checks = <String, _Check>{};

  final _turnedDown = <String>{};

  final _told = ValueNotifier<({String site, int titles})?>(null);
  VoidCallback? _close;
  Timer? _soon;

  _Check _of(String url) => _checks[siteOf(url)] ??= _Check(url);

  void met(String url) {
    _of(url)
      ..untold = true
      ..mayTry = false;
    _soon ??= Timer(ShioriMotion.exitSlow, _tell);
  }

  void metByPicture(String url, VoidCallback again) {
    if (_turnedDown.contains(siteOf(url))) return;
    met(url);
    _of(url).waiting[url] = (again: again, page: null);
  }

  bool waitsForPerson(String url) => !(_checks[siteOf(url)]?.mayTry ?? true);

  void tryAgain(String url) => _checks[siteOf(url)]?.mayTry = true;

  VoidCallback waitFor(
    String url,
    VoidCallback again, {
    Object? who,
    bool? page,
  }) {
    final check = _of(url);
    final key = who ?? Object();
    final waiting = (again: again, page: page);
    check.waiting[key] = waiting;
    // Microtask: must not run during a build
    scheduleMicrotask(_tell);
    return () {
      if (check.waiting[key] != waiting) return;
      check.waiting.remove(key);
      scheduleMicrotask(_tell);
    };
  }

  Future<bool> open(String url) async {
    final context = navigatorKey.currentContext;
    if (context == null) return false;
    final pages = [
      for (final (:again, :page) in [...?_checks[siteOf(url)]?.waiting.values])
        if (page ?? false) again,
    ];
    _hide();
    final passed = await context.push<bool>(
      '/mangawebview',
      extra: {'url': url, 'title': '', 'check': true},
    );
    if (passed ?? false) {
      pass(url);
      return true;
    }
    tryAgain(url);
    for (final again in pages) {
      again();
    }
    _tell();
    return false;
  }

  @visibleForTesting
  void pass(String url) {
    final site = siteOf(url);
    final sites = [
      for (final other in _checks.keys)
        if (other == site ||
            other.endsWith('.$site') ||
            site.endsWith('.$other'))
          other,
    ];
    final waiting = [
      for (final site in sites) ..._checks.remove(site)!.waiting.values,
    ];
    _turnedDown.removeAll(sites);
    for (final (:again, page: _) in waiting) {
      again();
    }
    _tell();
  }

  void _turnDown(String site) {
    _turnedDown.add(site);
    _checks[site]
      ?..untold = false
      ..waiting.removeWhere((_, waiting) => waiting.page == null);
    _tell();
  }

  void _hide() {
    _soon?.cancel();
    _soon = null;
    _close?.call();
    _close = null;
  }

  void _tell() {
    for (final check in _checks.values) {
      if (check.onPage) check.untold = false;
    }
    _checks.removeWhere((_, check) => !check.untold && check.waiting.isEmpty);
    final next = _checks.entries
        .where((check) => check.value.wantsMessage)
        .firstOrNull;
    if (next == null) return _hide();
    _soon?.cancel();
    _soon = null;
    _told.value = (site: next.key, titles: next.value.titles);
    _close ??= standingCard(
      (_) => ValueListenableBuilder(
        valueListenable: _told,
        builder: (_, told, _) {
          final (:site, :titles) = told!;
          return ShioriAskToast(
            icon: Symbols.shield_person_rounded,
            title: localizedMessage((l10n) => l10n.site_check_title(site)),
            message: titles == 0
                ? null
                : localizedMessage((l10n) => l10n.site_check_waiting(titles)),
            action: ShioriToastAction(
              localizedMessage((l10n) => l10n.open),
              () => unawaited(open(_checks[site]!.url)),
              semanticLabel: localizedMessage((l10n) => l10n.site_check_open),
            ),
            closeLabel: localizedMessage((l10n) => l10n.dismiss),
            onClose: () => _turnDown(site),
          );
        },
      ),
    );
  }

  @visibleForTesting
  void forget() {
    _checks.clear();
    _turnedDown.clear();
    _hide();
  }
}

class AfterSiteCheck extends StatefulWidget {
  const AfterSiteCheck({
    super.key,
    required this.url,
    required this.again,
    this.says = false,
    required this.child,
  });

  final String? url;
  final VoidCallback again;
  final bool says;
  final Widget child;

  @override
  State<AfterSiteCheck> createState() => _AfterSiteCheckState();
}

class _AfterSiteCheckState extends State<AfterSiteCheck> {
  VoidCallback? _leave;

  void _wait() {
    _leave?.call();
    _leave = switch (widget.url) {
      null => null,
      final url => siteChecks.waitFor(url, () {
        if (mounted) widget.again();
      }, page: widget.says ? TickerMode.valuesOf(context).enabled : null),
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _wait();
  }

  @override
  void didUpdateWidget(AfterSiteCheck old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url || old.says != widget.says) _wait();
  }

  @override
  void dispose() {
    _leave?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
