import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/platform_utils.dart';

enum TabBarStyle { glass, plain, small }

class TabBarChoice extends Notifier<TabBarStyle?> {
  @override
  TabBarStyle? build() {
    ref.watch(settingsRowProvider);
    final settings = settingsRepository.current;
    return TabBarStyle.values.asNameMap()[settings.tabBarStyle] ??
        (settings.useFloatingNavigationBar == true ? TabBarStyle.glass : null);
  }

  void set(TabBarStyle value) {
    state = value;
    settingsRepository.update((s) => s.tabBarStyle = value.name);
  }
}

final tabBarChoiceProvider = NotifierProvider<TabBarChoice, TabBarStyle?>(
  TabBarChoice.new,
);

final tabBarStyleProvider = Provider<TabBarStyle>((ref) {
  if (isTv) return TabBarStyle.plain;
  return ref.watch(tabBarChoiceProvider) ??
      (isIOS ? TabBarStyle.glass : TabBarStyle.plain);
});
