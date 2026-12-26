import 'package:pseudom/src/selector/attribute_matcher.dart';

class AttributeSelector {
  final String attribute;
  final AttributeMatcher attributeMatcher;
  final String? value;

  AttributeSelector(
    this.attribute,
    this.attributeMatcher,
    this.value, {
    this.ignoreCase,
    this.anyNamespace = false,
  });

  /// True for `[a="b" i]`, false for `s`, null for HTML's default
  final bool? ignoreCase;

  final bool anyNamespace;

  late final String lowerAttribute = attribute.toLowerCase();

  @override
  String toString() {
    return "attribute=$attribute,attributeMatcher=$attributeMatcher,value=$value";
  }
}
