import 'package:go_router/go_router.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/haptics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

mixin ActivitySelection<T extends StatefulWidget> on State<T> {
  final selected = <int>{};

  ValueChanged<int>? get onSelectionChanged;

  void selectAll();

  List<ShioriBarAction> selectionActions(BuildContext context);

  void setSelection(Iterable<int> ids) {
    final next = ids.toSet();
    if (next.isEmpty && selected.isEmpty) return;
    setState(
      () => selected
        ..clear()
        ..addAll(next),
    );
    onSelectionChanged?.call(selected.length);
  }

  void toggle(Iterable<int> ids) {
    selectionHaptic();
    setSelection(
      selected.containsAll(ids)
          ? selected.difference(ids.toSet())
          : {...selected, ...ids},
    );
  }

  void clearSelection() => setSelection(const []);
}

ShioriBarAction titlePageAction(
  BuildContext context,
  Set<int> titles,
  VoidCallback done,
) => ShioriBarAction(
  id: 'title',
  icon: const Icon(Symbols.menu_book_rounded),
  label: context.l10n.title_page,
  onPressed: titles.length != 1
      ? null
      : () {
          done();
          context.push('/manga-reader/detail', extra: titles.single);
        },
);
