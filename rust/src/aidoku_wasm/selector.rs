//! Match like SwiftSoup, which sources expect. Bad selectors match nothing

use std::cmp::Ordering;

use ego_tree::NodeId;
use regex::Regex;
use scraper::{ElementRef, Html};

use super::page_text::{data_of, own_text_of, text_of};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Combinator {
    Descendant,
    Child,
    NextSibling,
    SubsequentSibling,
}

#[derive(Debug)]
enum AttrMatcher {
    AnyNamed,
    Exists,
    Equal(String),
    NotEqual(String),
    Dash(String),
    Prefix(String),
    Suffix(String),
    Substring(String),
    Matching(Regex),
}

#[derive(Debug)]
struct AttrSelector {
    name: String,
    matcher: AttrMatcher,
}

#[derive(Debug)]
enum Pseudo {
    Empty,
    Blank,
    Root,
    Only { of_type: bool },
    Nth { step: i64, offset: i64, from_end: bool, of_type: bool },
    Index(Ordering, i64),
    Contains(String),
    ContainsOwn(String),
    ContainsData(String),
    Matches(Regex),
    MatchesOwn(Regex),
    Has(Vec<Chain>),
    Is(Vec<Chain>),
    Not(Vec<Chain>),
    Never,
}

#[derive(Debug, Default)]
struct Compound {
    tag: Option<String>,
    id: Option<String>,
    classes: Vec<String>,
    attrs: Vec<AttrSelector>,
    pseudos: Vec<Pseudo>,
}

type Chain = Vec<(Combinator, Compound)>;

fn parse(query: &str) -> Vec<Chain> {
    let mut reader = Reader { chars: query.chars().collect(), at: 0 };
    let mut groups = vec![reader.chain()];
    while reader.peek().is_some() {
        reader.at += 1;
        groups.push(reader.chain());
    }
    groups
}

struct Reader {
    chars: Vec<char>,
    at: usize,
}

impl Reader {
    fn peek(&self) -> Option<char> {
        self.chars.get(self.at).copied()
    }

    fn skip_spaces(&mut self) {
        while self.peek().is_some_and(char::is_whitespace) {
            self.at += 1;
        }
    }

    fn chain(&mut self) -> Chain {
        let mut chain = Chain::new();
        loop {
            self.skip_spaces();
            let combinator = match self.peek() {
                Some('>') => Combinator::Child,
                Some('+') => Combinator::NextSibling,
                Some('~') => Combinator::SubsequentSibling,
                _ => Combinator::Descendant,
            };
            if combinator != Combinator::Descendant {
                self.at += 1;
                self.skip_spaces();
            }
            if matches!(self.peek(), None | Some(',')) {
                return chain;
            }
            chain.push((combinator, self.compound()));
        }
    }

    fn compound(&mut self) -> Compound {
        let mut compound = Compound::default();
        while let Some(c) = self.peek() {
            match c {
                '#' => {
                    self.at += 1;
                    compound.id = Some(self.ident());
                }
                '.' => {
                    self.at += 1;
                    compound.classes.push(self.ident());
                }
                '[' => compound.attrs.push(parse_attr(&self.bracketed(']'))),
                ':' => {
                    self.at += 1;
                    let name = self.ident();
                    let argument = (self.peek() == Some('(')).then(|| self.bracketed(')'));
                    compound
                        .pseudos
                        .push(parse_pseudo(&name, argument).unwrap_or(Pseudo::Never));
                }
                '*' => self.at += 1,
                ',' | '>' | '+' | '~' => break,
                c if c.is_whitespace() => break,
                _ => {
                    let tag = self.ident();
                    if tag.is_empty() {
                        self.at += 1;
                        compound.pseudos.push(Pseudo::Never);
                    } else {
                        compound.tag = Some(tag.to_lowercase());
                    }
                }
            }
        }
        compound
    }

    fn ident(&mut self) -> String {
        let mut out = String::new();
        while let Some(c) = self.peek() {
            if c == '\\' {
                self.at += 1;
                out.extend(self.escaped());
            } else if c.is_alphanumeric() || c == '-' || c == '_' {
                self.at += 1;
                out.push(c);
            } else {
                break;
            }
        }
        out
    }

    fn escaped(&mut self) -> Option<char> {
        let first = self.peek()?;
        let digits: String = self.chars[self.at..]
            .iter()
            .take(6)
            .take_while(|c| c.is_ascii_hexdigit())
            .collect();
        if digits.is_empty() {
            self.at += 1;
            return Some(first);
        }
        self.at += digits.len();
        if self.peek().is_some_and(char::is_whitespace) {
            self.at += 1;
        }
        char::from_u32(u32::from_str_radix(&digits, 16).ok()?)
    }

    fn bracketed(&mut self, close: char) -> String {
        let open = self.chars[self.at];
        self.at += 1;
        let start = self.at;
        let mut depth = 1;
        while let Some(c) = self.peek() {
            let before = self.chars[self.at - 1];
            match c {
                '\\' => self.at += 1,
                '"' | '\'' if "(=,".contains(before) || before.is_whitespace() => {
                    let rest = &self.chars[self.at + 1..];
                    self.at += rest.iter().position(|q| *q == c).map_or(0, |i| i + 1);
                }
                c if c == open => depth += 1,
                c if c == close => depth -= 1,
                _ => {}
            }
            self.at += 1;
            if depth == 0 {
                return self.chars[start..self.at - 1].iter().collect();
            }
        }
        self.chars[start..].iter().collect()
    }
}

fn unquote(s: &str) -> &str {
    let s = s.trim();
    ['"', '\'']
        .into_iter()
        .find_map(|quote| s.strip_prefix(quote)?.strip_suffix(quote))
        .unwrap_or(s)
}

fn parse_attr(inner: &str) -> AttrSelector {
    let named = |name: &str, matcher| AttrSelector {
        name: name.trim().to_lowercase(),
        matcher,
    };
    let Some((name, value)) = inner.split_once('=') else {
        return match inner.trim().strip_prefix(['^', '*']) {
            Some(prefix) => named(prefix, AttrMatcher::AnyNamed),
            None => named(inner, AttrMatcher::Exists),
        };
    };
    let value = unquote(value);
    let lower = value.to_lowercase();
    let Some((operator_at, operator)) = name.char_indices().last() else {
        return named("", AttrMatcher::Equal(lower));
    };
    let matcher = match operator {
        '!' => AttrMatcher::NotEqual(lower),
        '^' => AttrMatcher::Prefix(lower),
        '$' => AttrMatcher::Suffix(lower),
        '*' => AttrMatcher::Substring(lower),
        '|' => AttrMatcher::Dash(lower),
        '~' => match Regex::new(value) {
            Ok(pattern) => AttrMatcher::Matching(pattern),
            Err(_) => AttrMatcher::Substring(lower),
        },
        _ => return named(name, AttrMatcher::Equal(lower)),
    };
    named(&name[..operator_at], matcher)
}

fn parse_pseudo(name: &str, argument: Option<String>) -> Option<Pseudo> {
    let argument = argument.unwrap_or_default();
    let words = || squash(unquote(&argument)).to_lowercase();
    let pattern = || Regex::new(unquote(&argument)).ok();
    let nth = |from_end, of_type| {
        let (step, offset) = parse_nth(&argument)?;
        Some(Pseudo::Nth { step, offset, from_end, of_type })
    };
    let first = |from_end, of_type| Pseudo::Nth { step: 0, offset: 1, from_end, of_type };
    let index = |side| Some(Pseudo::Index(side, unquote(&argument).parse().ok()?));
    Some(match name {
        "empty" => Pseudo::Empty,
        "blank" => Pseudo::Blank,
        "root" => Pseudo::Root,
        "first-child" | "first" | "firstChild" => first(false, false),
        "last-child" | "last" | "lastChild" => first(true, false),
        "first-of-type" | "firstOfType" => first(false, true),
        "last-of-type" | "lastOfType" => first(true, true),
        "only-child" | "onlyChild" => Pseudo::Only { of_type: false },
        "only-of-type" | "onlyOfType" => Pseudo::Only { of_type: true },
        "nth-child" | "nthChild" => nth(false, false)?,
        "nth-last-child" | "nthLastChild" => nth(true, false)?,
        "nth-of-type" | "nthOfType" => nth(false, true)?,
        "nth-last-of-type" | "nthLastOfType" => nth(true, true)?,
        "contains" | "icontains" => Pseudo::Contains(words()),
        "containsOwn" | "contains-own" | "icontainsOwn" | "icontains-own" => {
            Pseudo::ContainsOwn(words())
        }
        "containsData" => Pseudo::ContainsData(unquote(&argument).to_lowercase()),
        "matches" => Pseudo::Matches(pattern()?),
        "matchesOwn" | "matches-own" => Pseudo::MatchesOwn(pattern()?),
        "has" => Pseudo::Has(parse(&argument)),
        "not" => Pseudo::Not(parse(&argument)),
        "is" => Pseudo::Is(parse(&argument)),
        "eq" => index(Ordering::Equal)?,
        "lt" => index(Ordering::Less)?,
        "gt" => index(Ordering::Greater)?,
        _ => return None,
    })
}

fn parse_nth(argument: &str) -> Option<(i64, i64)> {
    let written: String = argument.split_whitespace().collect();
    match written.to_lowercase().as_str() {
        "odd" => Some((2, 1)),
        "even" => Some((2, 0)),
        written => {
            let Some((step, offset)) = written.split_once('n') else {
                return Some((0, written.parse().ok()?));
            };
            let step = match step {
                "" | "+" => 1,
                "-" => -1,
                number => number.parse().ok()?,
            };
            let offset = if offset.is_empty() { 0 } else { offset.parse().ok()? };
            Some((step, offset))
        }
    }
}

fn squash(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn before(e: ElementRef<'_>) -> impl Iterator<Item = ElementRef<'_>> {
    e.prev_siblings().filter_map(ElementRef::wrap)
}

fn after(e: ElementRef<'_>) -> impl Iterator<Item = ElementRef<'_>> {
    e.next_siblings().filter_map(ElementRef::wrap)
}

fn matches_attr(e: ElementRef, sel: &AttrSelector) -> bool {
    if let AttrMatcher::AnyNamed = sel.matcher {
        return e.value().attrs().any(|(name, _)| name.starts_with(&sel.name));
    }
    let Some(value) = e.value().attr(&sel.name) else {
        return matches!(sel.matcher, AttrMatcher::NotEqual(_));
    };
    let lower = || value.trim().to_lowercase();
    match &sel.matcher {
        AttrMatcher::AnyNamed | AttrMatcher::Exists => true,
        AttrMatcher::Equal(v) => lower() == *v,
        AttrMatcher::NotEqual(v) => lower() != *v,
        AttrMatcher::Prefix(v) => lower().starts_with(v),
        AttrMatcher::Suffix(v) => lower().ends_with(v),
        AttrMatcher::Substring(v) => lower().contains(v),
        AttrMatcher::Matching(pattern) => pattern.is_match(value),
        AttrMatcher::Dash(v) => lower()
            .strip_prefix(v.as_str())
            .is_some_and(|rest| rest.is_empty() || rest.starts_with('-')),
    }
}

fn matches_pseudo(root: NodeId, e: ElementRef, pseudo: &Pseudo) -> bool {
    let place = |from_end: bool, of_type: bool| {
        let alike = |s: &ElementRef| !of_type || s.value().name() == e.value().name();
        if from_end {
            after(e).filter(alike).count() as i64
        } else {
            before(e).filter(alike).count() as i64
        }
    };
    match pseudo {
        Pseudo::Empty => e.children().all(|child| {
            !child.value().is_element()
                && child.value().as_text().is_none_or(|text| text.trim().is_empty())
        }),
        Pseudo::Blank => text_of(*e).is_empty(),
        Pseudo::Root => {
            e.id() == root
                || e.parent().is_some_and(|p| p.id() == root && !p.value().is_element())
        }
        Pseudo::Only { of_type } => place(false, *of_type) + place(true, *of_type) == 0,
        Pseudo::Nth { step, offset, from_end, of_type } => {
            let past = place(*from_end, *of_type) + 1 - offset;
            if *step == 0 {
                past == 0
            } else {
                past % step == 0 && past / step >= 0
            }
        }
        Pseudo::Index(side, n) => place(false, false).cmp(n) == *side,
        Pseudo::Contains(words) => text_of(*e).to_lowercase().contains(words),
        Pseudo::ContainsOwn(words) => own_text_of(*e).to_lowercase().contains(words),
        Pseudo::ContainsData(words) => data_of(*e).to_lowercase().contains(words),
        Pseudo::Matches(pattern) => pattern.is_match(&text_of(*e)),
        Pseudo::MatchesOwn(pattern) => pattern.is_match(&own_text_of(*e)),
        Pseudo::Has(groups) => e
            .descendants()
            .skip(1)
            .filter_map(ElementRef::wrap)
            .any(|inner| matches_any(e.id(), inner, groups)),
        Pseudo::Is(groups) => matches_any(root, e, groups),
        Pseudo::Not(groups) => !matches_any(root, e, groups),
        Pseudo::Never => false,
    }
}

fn matches_compound(root: NodeId, e: ElementRef, compound: &Compound) -> bool {
    compound.tag.as_ref().is_none_or(|tag| e.value().name() == tag)
        && compound.id.as_ref().is_none_or(|id| e.value().id() == Some(id))
        && compound
            .classes
            .iter()
            .all(|class| e.value().classes().any(|c| c.eq_ignore_ascii_case(class)))
        && compound.attrs.iter().all(|attr| matches_attr(e, attr))
        && compound.pseudos.iter().all(|pseudo| matches_pseudo(root, e, pseudo))
}

fn matches_chain(root: NodeId, e: ElementRef, chain: &[(Combinator, Compound)]) -> bool {
    let Some(((combinator, compound), rest)) = chain.split_last() else {
        return false;
    };
    if !matches_compound(root, e, compound) {
        return false;
    }
    if rest.is_empty() && *combinator == Combinator::Descendant {
        return true;
    }
    if e.id() == root {
        return false;
    }
    let leads = |to: ElementRef| {
        if rest.is_empty() {
            to.id() == root
        } else {
            matches_chain(root, to, rest)
        }
    };
    match combinator {
        Combinator::Child => match e.parent() {
            Some(parent) => match ElementRef::wrap(parent) {
                Some(parent) => leads(parent),
                None => rest.is_empty() && parent.id() == root,
            },
            None => false,
        },
        Combinator::Descendant => {
            let mut above = e.ancestors().filter_map(ElementRef::wrap);
            loop {
                match above.next() {
                    Some(one) if leads(one) => return true,
                    Some(one) if one.id() != root => {}
                    _ => return false,
                }
            }
        }
        Combinator::NextSibling => before(e).next().is_some_and(leads),
        Combinator::SubsequentSibling => before(e).any(leads),
    }
}

fn matches_any(root: NodeId, e: ElementRef, groups: &[Chain]) -> bool {
    groups.iter().any(|chain| matches_chain(root, e, chain))
}

pub(crate) fn select(doc: &Html, root: NodeId, query: &str) -> Vec<NodeId> {
    let groups = parse(query);
    found(doc, root, &groups).collect()
}

pub(crate) fn select_first(doc: &Html, root: NodeId, query: &str) -> Option<NodeId> {
    let groups = parse(query);
    let first = found(doc, root, &groups).next();
    first
}

fn found<'a>(
    doc: &'a Html,
    root: NodeId,
    groups: &'a [Chain],
) -> impl Iterator<Item = NodeId> + 'a {
    doc.tree
        .get(root)
        .into_iter()
        .flat_map(|node| node.descendants())
        .filter_map(ElementRef::wrap)
        .filter(move |e| matches_any(root, *e, groups))
        .map(|e| e.id())
}

#[cfg(test)]
mod tests {
    use super::*;

    const PAGE: &str = r##"<!DOCTYPE html><html id="html"><head id="head">
<script id="script">let chapters = [1]</script></head><body id="body">
<div id="list" class="List md:flex"><p id="one" data-n="1">Chapter
   <b id="b">One</b></p><div id="inner"><p id="two" lang="en-US">Don't stop, (yet)</p></div>
<a id="link" href="/a?b!=c" title="x > y"></a></div>
<ul id="ul"><li id="l1">1</li><li id="l2">2</li><li id="l3">3</li><li id="l4">4</li></ul>
<input id="input" name="genre[]"></body></html>"##;

    fn ids(root: &str, query: &str) -> String {
        let doc = Html::parse_document(PAGE);
        let node = match root {
            "" => doc.tree.root().id(),
            root => select_first(&doc, doc.tree.root().id(), &format!("#{root}")).unwrap(),
        };
        let id = |n| ElementRef::wrap(doc.tree.get(n).unwrap()).unwrap().value().id().unwrap();
        let all: Vec<_> = select(&doc, node, query).into_iter().map(id).collect();
        assert_eq!(select_first(&doc, node, query).map(id), all.first().copied(), "{query}");
        all.join(" ")
    }

    #[test]
    fn selectors_find_what_swiftsoup_finds() {
        for (query, expected) in [
            ("p", "one two"),
            ("P, li:first-child", "one two l1"),
            ("div p", "one two"),
            ("div > p", "one two"),
            ("#list > p", "one"),
            ("#one + div p", "two"),
            ("p ~ a", "link"),
            (".list", "list"),
            (r".md\:flex", "list"),
            (r".\6d d\:flex > p", "one"),
            ("[name='genre[]']", "input"),
            ("a[href='/a?b!=c'][title*=\"> Y\"]", "link"),
            ("[data-n]", "one"),
            ("[^data-]", "one"),
            ("[lang|=en]", "two"),
            ("a[href~=b.=c$]", "link"),
            ("p[lang!=en-us]", "one"),
            ("li:nth-child(2n+1)", "l1 l3"),
            ("li:nth-child( -n + 2 )", "l1 l2"),
            ("li:nth-last-child(2)", "l3"),
            ("li:eq(1), li:gt(2)", "l2 l4"),
            ("li:lt(1)", "l1"),
            ("li:last-of-type", "l4"),
            ("p:contains(chapter one)", "one"),
            ("p:contains(Don't stop, (yet)), li:last-child", "two l4"),
            ("p:matches(^Chapter One$)", "one"),
            ("p:containsOwn(one)", ""),
            ("script:containsData(chapters)", "script"),
            (":contains(chapters)", ""),
            ("div:has(> p b)", "list"),
            ("div:has(p):not(#list)", "inner"),
            ("p:not(div div p)", "one"),
            ("body > :is(ul, input)", "ul input"),
            (":root", "html"),
            ("p:hover", ""),
            ("a::attr(href)", ""),
            ("p:hover, a", "link"),
            ("", ""),
        ] {
            assert_eq!(ids("", query), expected, "{query}");
        }
    }

    #[test]
    fn an_element_selects_itself_and_what_is_in_it() {
        for (root, query, expected) in [
            ("one", "p", "one"),
            ("list", "div p", "one two"),
            ("list", "> p", "one"),
            ("inner", "#list p", ""),
            ("list", "body p", ""),
            ("one", "+ div", ""),
            ("", "> html", "html"),
        ] {
            assert_eq!(ids(root, query), expected, "{root}: {query}");
        }
    }
}
