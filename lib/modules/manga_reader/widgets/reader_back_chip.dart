import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga_reader/widgets/reader_bottom_bar.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_lock.dart';
import 'package:mangayomi/providers/bar_buttons_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class WayBack extends ValueNotifier<int?> {
  WayBack() : super(null);

  int _turns = 0;
  int? _seen;

  void jumped({required int from, required int to, required int shown}) {
    if ((to - from).abs() <= 2) return;
    _turns = 0;
    _seen = shown;
    value = from;
  }

  void offer(int from, {required int shown}) {
    if (from == shown) return;
    _turns = 0;
    _seen = shown;
    value = from;
  }

  void shows(int page) {
    if (value == null || page == _seen) return;
    _seen = page;
    if (++_turns > 3) value = null;
  }

  void drop() => value = null;
}

class ReaderWayBack extends ConsumerWidget {
  const ReaderWayBack({
    super.key,
    required this.wayBack,
    required this.dragged,
    required this.barsShown,
    required this.onBack,
  });

  final WayBack wayBack;

  final ValueListenable<int?> dragged;
  final bool barsShown;
  final ValueChanged<int> onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(barNamesProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([wayBack, dragged]),
      builder: (context, _) {
        final back = wayBack.value;
        if (back == null || dragged.value != null || readerLock.locked.value) {
          return const SizedBox.shrink();
        }
        final low = max(
          MediaQuery.viewPaddingOf(context).bottom,
          MediaQuery.systemGestureInsetsOf(context).bottom,
        );
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: barsShown
                  ? ReaderBottomBar.heightAbove(context, names: names)
                  : low + ShioriSpace.s48,
            ),
            child: ReaderBackChip(
              page: back + 1,
              onBack: () {
                wayBack.drop();
                onBack(back);
              },
              onClose: wayBack.drop,
            ),
          ),
        );
      },
    );
  }
}

class ReaderBackChip extends StatelessWidget {
  const ReaderBackChip({
    super.key,
    required this.page,
    required this.onBack,
    required this.onClose,
  });

  final int page;
  final VoidCallback onBack;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.shiori.color;
    return InputChip(
      avatar: Icon(Symbols.undo_rounded, color: c.fg),
      label: Text(
        context.l10n.book_back_to_page('$page'),
        style: TextStyle(color: c.fg),
      ),
      backgroundColor: c.ink1,
      deleteIconColor: c.fg,
      onPressed: onBack,
      onDeleted: onClose,
    );
  }
}
