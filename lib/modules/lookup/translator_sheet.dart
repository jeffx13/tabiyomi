import 'package:mangayomi/utils/toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/ask_answerers.dart';
import 'package:mangayomi/modules/lookup/ask_settings.dart';
import 'package:mangayomi/modules/lookup/ask_texts.dart';
import 'package:mangayomi/modules/lookup/lookup_field.dart';
import 'package:mangayomi/modules/lookup/lookup_keys.dart';
import 'package:mangayomi/modules/lookup/lookup_texts.dart';
import 'package:mangayomi/modules/lookup/lookup_sources.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<void> pickTranslator(BuildContext context, {String? setUp}) async {
  await LookupKeys.load();
  if (!context.mounted) return;
  await showShioriSheet<void>(
    context,
    title: context.l10n.book_translator,
    useRootNavigator: false,
    builder: (_) => _TranslatorSheet(setUp),
  );
}

class _TranslatorSheet extends ConsumerStatefulWidget {
  const _TranslatorSheet(this.setUp);

  final String? setUp;

  @override
  ConsumerState<_TranslatorSheet> createState() => _TranslatorSheetState();
}

class _TranslatorSheetState extends ConsumerState<_TranslatorSheet> {
  late String? _setUp = widget.setUp;

  @override
  Widget build(BuildContext context) {
    final o = ref.watch(bookReaderOptionsProvider);
    final options = ref.read(bookReaderOptionsProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final id in translators)
          if (availableHere(id)) ...[
            ShioriChoiceRow(
              title: translatorLabel(context, id, o),
              subtitle: translatorAbout(context, id),
              selected: o.translator == id,
              onTap: () {
                setState(() => _setUp = id);
                if (!translatorReady(id, o)) return;
                options.set((x) => x.translator = id);
                Navigator.pop(context);
              },
            ),
            if (id == (_setUp ?? o.translator)) ?_keyFields(context, id, o),
          ],
        const SizedBox(height: ShioriSpace.s16),
      ],
    );
  }

  Widget? _keyFields(BuildContext context, String id, BookReaderOptions o) {
    final l10n = context.l10n;
    // Not ref, a field submits while the sheet closes
    final container = ProviderScope.containerOf(context, listen: false);
    void chooseReady() {
      if (_setUp == id &&
          translatorReady(id, container.read(bookReaderOptionsProvider))) {
        container
            .read(bookReaderOptionsProvider.notifier)
            .set((x) => x.translator = id);
      }
    }

    Future<void> storeKey(String key, String v) async {
      final kept = await LookupKeys.set(key, v);
      kept ? chooseReady() : botToast(l10n.book_translator_key_failed);
    }

    if (id == 'ai') {
      final ready = askConfig(o)?.ready ?? false;
      return ShioriSettingRow(
        title: l10n.ask_ai,
        value: ready ? askServiceName(context, askServiceId(o)) : null,
        subtitle: ready ? null : l10n.ask_translator_needs,
        arrow: true,
        onTap: () async {
          await showAskSettings(context);
          chooseReady();
        },
      );
    }
    final options = container.read(bookReaderOptionsProvider.notifier);
    void option(void Function(BookReaderOptions x) change) =>
        options.set(change);
    Widget labeled(String label, Widget field) =>
        ShioriSettingsGroup(title: label, children: [field]);
    final fields = switch (id) {
      'deepl' => [
        labeled(
          l10n.book_translator_key,
          LookupField(
            label: l10n.book_translator_key,
            initial: LookupKeys.get(LookupKeys.deepl),
            secret: true,
            onChanged: (v) => storeKey(LookupKeys.deepl, v),
          ),
        ),
      ],
      'azure' => [
        labeled(
          l10n.book_translator_key,
          LookupField(
            label: l10n.book_translator_key,
            initial: LookupKeys.get(LookupKeys.azure),
            secret: true,
            onChanged: (v) => storeKey(LookupKeys.azure, v),
          ),
        ),
        labeled(
          l10n.book_translator_region,
          LookupField(
            label: l10n.book_translator_region,
            hint: 'eastasia',
            initial: o.azureRegion,
            onChanged: (v) => option((x) => x.azureRegion = v.trim()),
          ),
        ),
      ],
      _ => null,
    };
    if (fields == null) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...fields,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
          child: Text(
            l10n.book_translator_keys_stay,
            style: context.shiori.text.meta.copyWith(
              color: context.shiori.color.fgMuted,
            ),
          ),
        ),
      ],
    );
  }
}
