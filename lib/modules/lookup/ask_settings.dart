import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/ask_answerers.dart';
import 'package:mangayomi/modules/lookup/ask_overview.dart';
import 'package:mangayomi/modules/lookup/ask_service_page.dart';
import 'package:mangayomi/modules/lookup/ask_services.dart';
import 'package:mangayomi/modules/lookup/ask_texts.dart';
import 'package:mangayomi/modules/lookup/lookup_keys.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/router/router.dart' show createRoute;
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<void> showAskSettings(
  BuildContext context, {
  String? service,
  bool add = false,
}) => showShioriSheet<void>(
  context,
  scrollable: false,
  useRootNavigator: false,
  builder: (context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.85,
    child: _AskSheet(service: service, add: add),
  ),
);

void pushAskSettings(BuildContext context) => openAskPage(context);

class AskRow extends ConsumerStatefulWidget {
  const AskRow({super.key, required this.inSheet});

  final bool inSheet;

  @override
  ConsumerState<AskRow> createState() => _AskRowState();
}

class _AskRowState extends ConsumerState<AskRow> with AskDeviceWatch {
  @override
  Widget build(BuildContext context) {
    final id = serviceInUse(ref.watch(bookReaderOptionsProvider));
    return ShioriSettingRow(
      title: context.l10n.ask_who_answers,
      value: id.isEmpty ? context.l10n.ask_none : askServiceName(context, id),
      onTap: () => widget.inSheet
          ? unawaited(showAskSettings(context))
          : pushAskSettings(context),
    );
  }
}

mixin AskDeviceWatch<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String? device;
  bool keysRead = false;

  @override
  void initState() {
    super.initState();
    LookupKeys.changed.addListener(_keysChanged);
    deviceModelState().then((state) {
      if (mounted) setState(() => device = state);
    });
    LookupKeys.load().then((_) {
      if (mounted) setState(() => keysRead = true);
    });
  }

  @override
  void dispose() {
    LookupKeys.changed.removeListener(_keysChanged);
    super.dispose();
  }

  void _keysChanged() {
    if (mounted) setState(() {});
  }

  String serviceInUse(BookReaderOptions o) {
    final id = askServiceId(o);
    return id.isEmpty && device == 'available' ? deviceService : id;
  }
}

String _title(BuildContext context, String? service, bool add) => add
    ? context.l10n.ask_add_service
    : service != null
    ? askServiceName(context, service)
    : context.l10n.ask_ai;

Widget _content(String? service, bool add) => add
    ? const AskAddService()
    : service != null
    ? AskServicePage(service)
    : const AskOverview();

void openAskPage(BuildContext context, {String? service, bool add = false}) {
  final sheet = context.findAncestorWidgetOfExactType<_AskSheet>() != null;
  Navigator.of(context).push(
    sheet
        ? MaterialPageRoute<void>(
            builder: (_) => _SheetPage(service: service, add: add),
          )
        : createRoute<void>(
            page: Builder(
              builder: (context) => Scaffold(
                appBar: AppBar(title: WholeText(_title(context, service, add))),
                body: ListView(
                  padding: pageInsets(context),
                  children: [_content(service, add)],
                ),
              ),
            ),
          ),
  );
}

class _AskSheet extends StatefulWidget {
  const _AskSheet({this.service, required this.add});
  final String? service;
  final bool add;

  @override
  State<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<_AskSheet> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final service = aiService(widget.service ?? '')?.id;
    Route<void> page(String? service, bool add) => MaterialPageRoute<void>(
      builder: (_) => _SheetPage(service: service, add: add),
    );
    return NavigatorPopHandler(
      onPopWithResult: (_) => _navigator.currentState?.maybePop(),
      child: ClipRect(
        child: Navigator(
          key: _navigator,
          onGenerateInitialRoutes: (_, _) => [
            page(null, false),
            if (service != null || widget.add) page(service, widget.add),
          ],
          onGenerateRoute: (_) => page(null, false),
        ),
      ),
    );
  }
}

class _SheetPage extends StatelessWidget {
  const _SheetPage({this.service, required this.add});
  final String? service;
  final bool add;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final back = ModalRoute.of(context)?.canPop ?? false;
    final side = SizedBox(width: tokens.density.minTarget);
    return Material(
      color:
          Theme.of(context).bottomSheetTheme.modalBackgroundColor ??
          tokens.color.ink1,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s4),
            child: Row(
              children: [
                if (back)
                  IconButton(
                    tooltip: context.l10n.book_lookup_back,
                    icon: const Icon(Symbols.arrow_back_rounded),
                    onPressed: () => Navigator.pop(context),
                  )
                else
                  side,
                Expanded(
                  child: Semantics(
                    header: true,
                    child: WholeText(
                      _title(context, service, add),
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      style: tokens.text.section.copyWith(
                        color: tokens.color.fg,
                      ),
                    ),
                  ),
                ),
                side,
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(
                bottom: ShioriSpace.s8 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [_content(service, add)],
            ),
          ),
        ],
      ),
    );
  }
}
