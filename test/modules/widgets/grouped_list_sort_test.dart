import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/custom_sliver_grouped_list_view.dart';

void main() {
  late int groupByCalls;

  setUp(() => groupByCalls = 0);

  Widget host(List<int> elements) => MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        slivers: [
          CustomSliverGroupedListView<int, String>(
            elements: elements,
            groupBy: (i) {
              groupByCalls++;
              return 'group ${i % 5}';
            },
            groupSeparatorBuilder: (g) => SizedBox(height: 20, child: Text(g)),
            itemBuilder: (context, i) =>
                SizedBox(height: 40, child: Text('item $i')),
          ),
        ],
      ),
    ),
  );

  List<int> freshCopy(List<int> of) => [...of];

  testWidgets('a rebuild with the same contents does not re-sort', (
    tester,
  ) async {
    final elements = List<int>.generate(300, (i) => 300 - i);
    await tester.pumpWidget(host(elements));
    await tester.pumpAndSettle();

    final afterFirstBuild = groupByCalls;
    expect(afterFirstBuild, greaterThan(0), reason: 'it should sort once');

    for (var i = 0; i < 5; i++) {
      await tester.pumpWidget(host(freshCopy(elements)));
      await tester.pumpAndSettle();
    }

    expect(
      groupByCalls - afterFirstBuild,
      lessThan(afterFirstBuild),
      reason: 'five rebuilds cost more than the original sort, so it re-sorted',
    );
  });

  testWidgets('changed contents do re-sort', (tester) async {
    final elements = List<int>.generate(300, (i) => 300 - i);
    await tester.pumpWidget(host(elements));
    await tester.pumpAndSettle();
    final afterFirstBuild = groupByCalls;

    await tester.pumpWidget(host([...elements, 301, 302, 303]));
    await tester.pumpAndSettle();

    expect(
      groupByCalls - afterFirstBuild,
      greaterThan(afterFirstBuild ~/ 2),
      reason: 'new data has to be sorted, memo or not',
    );
  });

  testWidgets('the order it produces is unchanged', (tester) async {
    final elements = [5, 3, 1, 4, 2];
    await tester.pumpWidget(host(elements));
    await tester.pumpAndSettle();

    final shown = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .where((d) => d != null && d.startsWith('item '))
        .toList();
    expect(shown, ['item 5', 'item 1', 'item 2', 'item 3', 'item 4']);
  });
}
