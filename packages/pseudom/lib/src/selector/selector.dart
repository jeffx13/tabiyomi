import 'package:html/dom.dart';
import 'package:pseudom/src/selector/attribute_matcher.dart';
import 'package:pseudom/src/selector/attribute_selector.dart';
import 'package:pseudom/src/selector/pseudo_selector.dart';
import 'package:pseudom/src/selector/selector_combinator.dart';

final _whitespace = RegExp(r'[ \t\n\f\r]+');

/// The parser lowercases HTML names, but not SVG or MathML (viewBox)
bool _isHtml(Element element) =>
    element.namespaceUri == null ||
    element.namespaceUri == 'http://www.w3.org/1999/xhtml';

/// HTML's attributes that match in any case unless the selector says `s`
const _caseInsensitiveValues = {
  'accept', 'accept-charset', 'align', 'alink', 'axis', 'bgcolor', 'charset', //
  'checked', 'clear', 'codetype', 'color', 'compact', 'declare', 'defer',
  'dir', 'direction', 'disabled', 'enctype', 'face', 'frame', 'hreflang',
  'http-equiv', 'lang', 'language', 'link', 'media', 'method', 'multiple',
  'nohref', 'noresize', 'noshade', 'nowrap', 'readonly', 'rel', 'rev',
  'rules', 'scope', 'scrolling', 'selected', 'shape', 'target', 'text',
  'type', 'valign', 'valuetype', 'vlink',
};

class Selector {
  String? tagName;
  List<String> ids = [];
  List<AttributeSelector> attributeSelectors = [];
  List<PseudoSelector> pseudoSelectors = [];

  /// No HTML element can match, e.g. `|div` (no namespace)
  bool impossible = false;

  /// Relation to the previous part. For the first part of a relative
  /// selector (`> img` in `:has(> img)`), to the anchor element
  SelectorCombinator combinator = SelectorCombinator.descendant;

  late final String? _lowerTagName = tagName?.toLowerCase();

  @override
  String toString() {
    return "com=$combinator,ids=$ids,tagName=$tagName,attributeSelectors=$attributeSelectors,pseudoSelectors=$pseudoSelectors";
  }

  bool matches(Element node) {
    if (impossible) {
      return false;
    }
    for (final id in ids) {
      if (node.id != id) {
        return false;
      }
    }

    final html = _isHtml(node);
    // SVG and MathML names match in any case too (clippath for clipPath)
    if (tagName != null &&
        node.localName != tagName &&
        (html ? node.localName : node.localName?.toLowerCase()) !=
            _lowerTagName) {
      return false;
    }

    for (final attributeSelector in attributeSelectors) {
      var value = _attribute(node, attributeSelector, html);
      if (value == null) {
        return false;
      }
      var wanted = attributeSelector.value;
      if (wanted == null) {
        continue;
      }
      if (attributeSelector.ignoreCase ??
          _caseInsensitiveValues.contains(attributeSelector.lowerAttribute)) {
        value = _asciiLower(value);
        wanted = _asciiLower(wanted);
      }

      // ~= (and .class) matches a whole word, |= the value or value-,
      // and ~=, ^=, $=, *= with "" match nothing
      final matched = switch (attributeSelector.attributeMatcher) {
        AttributeMatcher.exact => value == wanted,
        AttributeMatcher.includes =>
          wanted.isNotEmpty && value.split(_whitespace).contains(wanted),
        AttributeMatcher.dash =>
          value == wanted || value.startsWith('$wanted-'),
        AttributeMatcher.prefix =>
          wanted.isNotEmpty && value.startsWith(wanted),
        AttributeMatcher.suffix => wanted.isNotEmpty && value.endsWith(wanted),
        AttributeMatcher.substring =>
          wanted.isNotEmpty && value.contains(wanted),
        AttributeMatcher.exists => true,
      };
      if (!matched) {
        return false;
      }
    }

    for (var pseudoSelector in pseudoSelectors) {
      if (!pseudoSelector.matches(node)) {
        return false;
      }
    }

    return true;
  }

  /// Any case on SVG and MathML too (viewbox for viewBox).
  /// `*|` matches any namespace (xlink:href for href)
  static String? _attribute(
    Element node,
    AttributeSelector selector,
    bool html,
  ) {
    final attributes = node.attributes;
    final value = attributes[selector.attribute] ??
        (html ? attributes[selector.lowerAttribute] : null);
    if (value != null || (html && !selector.anyNamespace)) {
      return value;
    }
    for (final MapEntry(:key, :value) in attributes.entries) {
      final name = key is AttributeName
          ? (selector.anyNamespace ? key.name : null)
          : key as String;
      if (name != null && name.toLowerCase() == selector.lowerAttribute) {
        return value;
      }
    }
    return null;
  }
}

final _asciiUpper = RegExp('[A-Z]');

String _asciiLower(String s) =>
    s.replaceAllMapped(_asciiUpper, (m) => m[0]!.toLowerCase());
