import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/browse/global_search/no_sources_reason.dart';

void main() {
  test('says why there is nothing to search', () {
    for (final (installed, pinnedOnly, hidden, reason) in [
      (0, false, false, NoSourcesReason.noneInstalled),
      (0, true, false, NoSourcesReason.noneInstalled),
      (0, false, true, NoSourcesReason.allHidden),
      (0, true, true, NoSourcesReason.allHidden),
      (12, true, true, NoSourcesReason.nonePinned),
      (3, false, false, NoSourcesReason.allNsfw),
    ]) {
      expect(
        noSourcesReason(
          installed: installed,
          pinnedOnly: pinnedOnly,
          hidden: hidden,
        ),
        reason,
        reason:
            '$installed installed, pinned only: $pinnedOnly, hidden: $hidden',
      );
    }
  });
}
