import 'package:html/dom.dart';

// Sibling positions are cached per search, the DOM may change in between
var _search = 0;
var _depth = 0;
Element? _scope;

/// `:scope` is [scope], unless an outer search (`:is()` in a select) set it
T searching<T>(Element? scope, T Function() search) {
  if (_depth == 0) {
    _search++;
    _scope = scope;
  }
  _depth++;
  try {
    return search();
  } finally {
    if (--_depth == 0) {
      _scope = null;
    }
  }
}

Element? get scopeElement => _scope;

String _type(Element element) => '${element.namespaceUri} ${element.localName}';

/// Cached once per search
final class _Children {
  _Children(this.search, Node parent)
      : elements = [
          for (final node in parent.nodes)
            if (node is Element) node,
        ] {
    for (var i = 0; i < elements.length; i++) {
      index[elements[i]] = i;
    }
  }

  final int search;
  final List<Element> elements;
  final index = <Element, int>{};
  Map<Element, (int, int)>? _ofType;
  Map<Object, Map<Element, (int, int)>>? _filtered;

  (int, int) ofType(Element element) {
    final known = _ofType;
    if (known != null) {
      return known[element]!;
    }
    final groups = <String, List<Element>>{};
    for (final e in elements) {
      (groups[_type(e)] ??= []).add(e);
    }
    final made = _ofType = {};
    for (final group in groups.values) {
      for (var i = 0; i < group.length; i++) {
        made[group[i]] = (i, group.length);
      }
    }
    return made[element]!;
  }

  /// (-1, count) if it fails [test]. [key] identifies [test] in the cache
  (int, int) among(Element element, Object key, bool Function(Element) test) {
    final filtered = _filtered ??= {};
    final made = filtered[key] ??= () {
      final passing = elements.where(test).toList();
      return {
        for (var i = 0; i < passing.length; i++)
          passing[i]: (i, passing.length),
      };
    }();
    return made[element] ?? (-1, made.length);
  }

  int last(Object key, bool Function(Element) test) =>
      (_last ??= {})[key] ??= elements.lastIndexWhere(test);
  Map<Object, int>? _last;
}

final _children = Expando<_Children>();

_Children? _childrenOf(Element element) {
  final parent = element.parentNode;
  if (parent == null) {
    return null;
  }
  final known = _children[parent];
  if (known != null && _depth > 0 && known.search == _search) {
    return known;
  }
  return _children[parent] = _Children(_search, parent);
}

/// The root's parent is the document. No parent counts as an only child
(int, int) position(Element element) {
  final children = _childrenOf(element);
  return children == null
      ? (0, 1)
      : (children.index[element]!, children.elements.length);
}

(int, int) typePosition(Element element) =>
    _childrenOf(element)?.ofType(element) ?? (0, 1);

(int, int) positionAmong(
  Element element,
  Object key,
  bool Function(Element) test,
) =>
    _childrenOf(element)?.among(element, key, test) ??
    (test(element) ? (0, 1) : (-1, 0));

bool passesAfter(Element element, Object key, bool Function(Element) test) {
  final children = _childrenOf(element);
  return children != null &&
      children.last(key, test) > children.index[element]!;
}

/// Nearest first
Iterable<Element> before(Element element) sync* {
  final children = _childrenOf(element);
  if (children == null) {
    return;
  }
  final elements = children.elements;
  for (var i = children.index[element]! - 1; i >= 0; i--) {
    yield elements[i];
  }
}

Element? previous(Element element) {
  final children = _childrenOf(element);
  if (children == null) {
    return null;
  }
  final i = children.index[element]!;
  return i > 0 ? children.elements[i - 1] : null;
}

/// Nearest first
Iterable<Element> after(Element element) sync* {
  final children = _childrenOf(element);
  if (children == null) {
    return;
  }
  final elements = children.elements;
  for (var i = children.index[element]! + 1; i < elements.length; i++) {
    yield elements[i];
  }
}

/// In document order
Iterable<Element> below(Node node) sync* {
  final stack = <Element>[];
  void push(Node parent) {
    final nodes = parent.nodes;
    for (var i = nodes.length - 1; i >= 0; i--) {
      final child = nodes[i];
      if (child is Element) {
        stack.add(child);
      }
    }
  }

  push(node);
  while (stack.isNotEmpty) {
    final element = stack.removeLast();
    yield element;
    push(element);
  }
}
