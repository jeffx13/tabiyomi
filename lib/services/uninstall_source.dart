import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/get_source_baseurl.dart';
import 'package:mangayomi/services/http/m_client.dart';

Future<void> uninstallSource(ProviderContainer container, Source source) async {
  final addresses = {
    source.baseUrl,
    container.read(sourceBaseUrlProvider(source: source)),
  };
  await sourceRepository.uninstall(source);
  final others = [
    for (final other in sourceRepository.getAdded())
      if (other.id != source.id) other.baseUrl,
  ];
  for (final address in addresses) {
    await MClient.signOutUnlessShared(address, others);
  }
}
