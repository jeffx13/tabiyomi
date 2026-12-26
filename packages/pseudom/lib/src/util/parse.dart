import 'package:antlr4/antlr4.dart';
import 'package:pseudom/src/csslib/CSSLexer.dart';
import 'package:pseudom/src/csslib/CSSParser.dart';
import 'package:pseudom/src/selector/css_selector_group_visitor.dart';
import 'package:pseudom/src/selector/selector_combinator.dart';
import 'package:pseudom/src/selector/selector_group.dart';
import 'package:pseudom/src/selector/selector_groups.dart';
import 'package:pseudom/src/util/arguments.dart';

/// Throws [FormatException] where a browser would, instead of using
/// ANTLR's error recovery. [relative] allows a leading combinator (`> li`)
SelectorGroups parse(String selector, {bool relative = true}) {
  CSSLexer.checkVersion();
  CSSParser.checkVersion();
  final lexer = CSSLexer(
    InputStream.fromString(encodeArguments(closeAtEnd(selector))),
  )
    ..removeErrorListeners()
    ..addErrorListener(_refuse);
  final tokens = CommonTokenStream(lexer)..fill();
  // The grammar silently skips unknown characters
  if (tokens.getTokens()!.any(
        (token) => token.type == CSSLexer.TOKEN_UnexpectedCharacter,
      )) {
    throw FormatException('Unexpected character in selector', selector);
  }
  final parser = CSSParser(tokens)
    ..removeErrorListeners()
    ..addErrorListener(_refuse);
  final tree = parser.selectorGroup();
  // The rule can stop early, leftover text is an error too
  if (tokens.LA(1) != Token.EOF) {
    throw FormatException('Unexpected text in selector', selector);
  }
  final List<SelectorGroup> groups = CSSSelectorGroupVisitor().visit(tree);
  if (!relative &&
      groups.any(
        (group) =>
            (group.selectors.firstOrNull?.combinator ??
                SelectorCombinator.descendant) !=
            SelectorCombinator.descendant,
      )) {
    throw FormatException('A selector here cannot start with >, + or ~');
  }
  return SelectorGroups(groups, selector);
}

final _refuse = _Refuse();

class _Refuse extends BaseErrorListener {
  @override
  void syntaxError(
    Recognizer<ATNSimulator> recognizer,
    Object? offendingSymbol,
    int? line,
    int charPositionInLine,
    String msg,
    RecognitionException? e,
  ) =>
      throw FormatException(msg);
}
