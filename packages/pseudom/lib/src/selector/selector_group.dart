import 'package:html/dom.dart';
import 'package:pseudom/src/selector/selector.dart';
import 'package:pseudom/src/selector/selector_combinator.dart';
import 'package:pseudom/src/util/tree.dart';

class SelectorGroup {
  final List<Selector> selectors;

  SelectorGroup(this.selectors);

  /// With `:scope`, matches aren't limited to below the searched element
  late final bool namesScope = selectors.any(
    (selector) => selector.pseudoSelectors.any((p) => p.type == 'scope'),
  );

  /// With an element as [scope], the first part is relative to it (below
  /// unless it starts with >, + or ~) and nothing matches [scope] or above.
  /// A document limits nothing. [memo] caches results for the same [scope]
  bool matches(
    Element element, {
    Node? scope,
    Map<(int, Element), bool>? memo,
  }) =>
      selectors.isNotEmpty &&
      _matches(
        element,
        selectors.length - 1,
        scope is Element ? scope : null,
        memo ?? {},
      );

  bool _matches(
    Element element,
    int index,
    Element? scope,
    Map<(int, Element), bool> memo,
  ) {
    if (index == selectors.length - 1) {
      return _test(element, index, scope, memo);
    }
    return memo[(index, element)] ??= _test(element, index, scope, memo);
  }

  bool _test(
    Element element,
    int index,
    Element? scope,
    Map<(int, Element), bool> memo,
  ) {
    final selector = selectors[index];
    if (!selector.matches(element)) {
      return false;
    }
    if (index == 0) {
      if (scope == null) {
        return true;
      }
      return switch (selector.combinator) {
        // Already known to be below [scope]
        SelectorCombinator.descendant => true,
        SelectorCombinator.child => element.parent == scope,
        SelectorCombinator.nextSibling => previous(element) == scope,
        SelectorCombinator.subsequentSibling => before(element).contains(scope),
      };
    }
    final left = index - 1;
    switch (selector.combinator) {
      case SelectorCombinator.child:
        final parent = element.parent;
        return parent != null &&
            parent != scope &&
            _matches(parent, left, scope, memo);
      case SelectorCombinator.descendant:
        for (var ancestor = element.parent;
            ancestor != null && ancestor != scope;
            ancestor = ancestor.parent) {
          if (_matches(ancestor, left, scope, memo)) {
            return true;
          }
        }
        return false;
      case SelectorCombinator.nextSibling:
        final sibling = previous(element);
        return sibling != null &&
            sibling != scope &&
            _matches(sibling, left, scope, memo);
      case SelectorCombinator.subsequentSibling:
        for (final sibling in before(element)) {
          if (sibling == scope) {
            return false;
          }
          if (_matches(sibling, left, scope, memo)) {
            return true;
          }
        }
        return false;
    }
  }
}
