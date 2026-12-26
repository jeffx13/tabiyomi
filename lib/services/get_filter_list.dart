import 'dart:convert';

import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/eval/mihon/install_metadata.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/source_code_errors.dart';

List<dynamic> getFilterList({required Source source}) {
  try {
    final filters = source.sourceCodeLanguage == SourceCodeLanguage.mihon
        ? source.getFilterList()?.filters ?? []
        : getCachedExtensionService(source, "").getFilterList().filters;
    SourceCodeErrors.clear(source.id);
    return filters;
  } catch (e, stack) {
    SourceCodeErrors.report(source, 'Filters', e, stack);
    return [];
  }
}

Future<bool> refreshFilterList(Source source, String androidProxyServer) async {
  if (source.sourceCodeLanguage == SourceCodeLanguage.aidoku) return true;
  if (source.sourceCodeLanguage != SourceCodeLanguage.mihon) return false;
  try {
    final filters = await fetchFilterListDalvik(
      MClient.init(reqcopyWith: {'useDartHttpClient': true}),
      source,
      androidProxyServer,
    );
    final said = jsonEncode(filters.toJson());
    if (filters.filters.isEmpty || said == source.filterList) return false;
    source.filterList = said;
    await sourceRepository.saveFilterList(source.id!, said);
    return true;
  } catch (_) {
    return false;
  }
}
