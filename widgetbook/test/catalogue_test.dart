import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori_widgetbook/main.dart';
import 'package:widgetbook/widgetbook.dart';

Iterable<(WidgetbookUseCase, String)> _useCases(
  List<WidgetbookNode> nodes, [
  List<String> parents = const [],
]) sync* {
  for (final node in nodes) {
    final names = [...parents, node.name];
    if (node is WidgetbookUseCase) {
      yield (node, names.join('/').replaceAll(' ', '-').toLowerCase());
    }
    yield* _useCases(node.children ?? const [], names);
  }
}

void main() {
  final useCases = _useCases(catalogue).toList();

  test('the catalogue has something to show', () {
    expect(useCases, isNotEmpty);
  });

  for (final (_, path) in useCases) {
    testWidgets('renders $path', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(ShioriCatalogue(initialRoute: '/?path=$path'));
      // Skeletons animate forever, so pump a fixed time instead of settling
      await tester.pump(const Duration(seconds: 1));

      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      // A bad path shows DefaultHomePage, which isn't exported: match by name
      expect(
        find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == 'DefaultHomePage',
        ),
        findsNothing,
      );
    });
  }
}
