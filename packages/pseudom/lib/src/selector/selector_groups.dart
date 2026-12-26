import 'package:html/dom.dart';
import 'package:pseudom/src/selector/selector_combinator.dart';
import 'package:pseudom/src/selector/selector_group.dart';
import 'package:pseudom/src/util/tree.dart';

class SelectorGroups {
  final List<SelectorGroup> groups;
  final String rawSelector;

  SelectorGroups(this.groups, this.rawSelector);

  /// Matches in document order. Below an element the whole selector must
  /// match inside it (like cheerio's find) unless it uses `:scope`
  Set<Element> select(Node node) =>
      searching(_scopeOf(node), () => {..._matching(node)});

  Element? selectFirst(Node node) =>
      searching(_scopeOf(node), () => _matching(node).firstOrNull);

  /// Ancestors and siblings aren't limited, as in `:not()` and `:is()`
  bool matches(Element element) => searching(
        element,
        () => groups.any((group) => group.matches(element)),
      );

  /// For `:has()`: looks below [element], or after it with + or ~
  bool hasMatch(Element element) => searching(element, () {
        for (final group in groups) {
          final memo = <(int, Element), bool>{};
          final parts = group.selectors;
          final first = parts.firstOrNull?.combinator;
          final sideways = first == SelectorCombinator.nextSibling ||
              first == SelectorCombinator.subsequentSibling;
          // Fast path for `~ p`
          if (parts.length == 1 &&
              first == SelectorCombinator.subsequentSibling) {
            final part = parts.single;
            if (passesAfter(element, part, part.matches)) {
              return true;
            }
            continue;
          }
          // Only look inside siblings if a later combinator goes down
          final down = parts.skip(1).any(
                (part) =>
                    part.combinator == SelectorCombinator.child ||
                    part.combinator == SelectorCombinator.descendant,
              );
          final candidates = !sideways
              ? below(element)
              : down
                  ? after(element)
                      .expand((sibling) => [sibling, ...below(sibling)])
                  : after(element);
          if (candidates.any(
            (candidate) => group.matches(candidate, scope: element, memo: memo),
          )) {
            return true;
          }
        }
        return false;
      });

  static Element? _scopeOf(Node node) => switch (node) {
        Element() => node,
        Document() => node.documentElement,
        _ => null,
      };

  Iterable<Element> _matching(Node node) {
    final memos = [for (final _ in groups) <(int, Element), bool>{}];
    return below(node).where((element) {
      for (var i = 0; i < groups.length; i++) {
        final group = groups[i];
        // `:scope` sets its own limit
        final scope = group.namesScope ? null : node;
        if (group.matches(element, scope: scope, memo: memos[i])) {
          return true;
        }
      }
      return false;
    });
  }
}
