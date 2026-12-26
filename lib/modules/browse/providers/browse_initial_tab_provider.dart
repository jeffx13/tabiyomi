import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/browse/browse_screen.dart';

class BrowseInitialTab extends Notifier<BrowseTab?> {
  @override
  BrowseTab? build() => null;

  void request(BrowseTab tab) => state = tab;

  void clear() {
    if (state != null) state = null;
  }
}

final browseInitialTabProvider = NotifierProvider<BrowseInitialTab, BrowseTab?>(
  BrowseInitialTab.new,
);
