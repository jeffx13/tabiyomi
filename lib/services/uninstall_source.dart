import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/aidoku/aidoku_ext_dart.dart' show SettingsStore;
import 'package:mangayomi/eval/aidoku/package.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/get_source_baseurl.dart';
import 'package:mangayomi/services/http/site_cookies.dart';

Future<void> uninstallSource(ProviderContainer container, Source source) async {
  final addresses = {
    source.baseUrl,
    container.read(sourceBaseUrlProvider(source: source)),
  };
  final engineKey = source.sourceCodeLanguage == SourceCodeLanguage.aidoku
      ? AidokuPackage.settingsKeyOf(source)
      : null;
  await sourceRepository.uninstall(source);
  forgetExtensionService(source.id);
  if (engineKey != null) SettingsStore.shared.forget(engineKey);
  final others = [
    for (final other in sourceRepository.getAdded())
      if (other.id != source.id) other.baseUrl,
  ];
  for (final address in addresses) {
    await SiteCookies.signOutUnlessShared(address, others);
  }
}
