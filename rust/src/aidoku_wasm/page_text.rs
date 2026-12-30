use ego_tree::iter::Edge;
use ego_tree::NodeRef;
use scraper::Node;

const BLOCKS: &[&str] = &[
    "address", "article", "aside", "audio", "blockquote", "body", "br", "canvas", "caption",
    "center", "col", "colgroup", "dd", "del", "details", "div", "dl", "dt", "fieldset",
    "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "head",
    "header", "hr", "html", "ins", "li", "main", "math", "menu", "nav", "noscript", "ol", "p",
    "pre", "section", "svg", "table", "tbody", "td", "template", "tfoot", "th", "thead",
    "title", "tr", "ul", "video",
];

pub(crate) fn is_data(text: NodeRef<Node>) -> bool {
    text.parent().is_some_and(
        |node| matches!(node.value(), Node::Element(e) if matches!(e.name(), "script" | "style")),
    )
}

pub(crate) fn text_of(node: NodeRef<Node>) -> String {
    let mut out = String::new();
    for edge in node.traverse() {
        let (Edge::Open(at) | Edge::Close(at)) = edge;
        match (at.value(), edge) {
            (Node::Text(text), Edge::Open(_)) if !is_data(at) => {
                push(&mut out, text);
            }
            (Node::Element(e), _) if BLOCKS.contains(&e.name()) => push(&mut out, " "),
            _ => {}
        }
    }
    out.truncate(out.trim_end().len());
    out
}

pub(crate) fn untrimmed_text_of(node: NodeRef<Node>) -> String {
    let mut out = String::new();
    for at in node.descendants() {
        match at.value() {
            Node::Text(text) if !is_data(at) => out.push_str(text),
            Node::Element(e)
                if BLOCKS.contains(&e.name())
                    && !out.is_empty()
                    && !out.ends_with(char::is_whitespace) =>
            {
                out.push(' ')
            }
            _ => {}
        }
    }
    out
}

pub(crate) fn own_text_of(node: NodeRef<Node>) -> String {
    let mut out = String::new();
    for child in node.children() {
        match child.value() {
            Node::Text(text) => push(&mut out, text),
            Node::Element(e) if e.name() == "br" => push(&mut out, " "),
            _ => {}
        }
    }
    out.truncate(out.trim_end().len());
    out
}

pub(crate) fn data_of(node: NodeRef<Node>) -> String {
    node.descendants()
        .filter_map(|at| match at.value() {
            Node::Text(text) if is_data(at) => Some(&**text),
            Node::Comment(comment) => Some(&**comment),
            _ => None,
        })
        .collect()
}

fn push(out: &mut String, text: &str) {
    for c in text.chars() {
        if !c.is_whitespace() {
            out.push(c);
        } else if !out.is_empty() && !out.ends_with(' ') {
            out.push(' ');
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use scraper::Html;

    #[test]
    fn text_reads_as_it_is_shown() {
        let doc = Html::parse_document(
            "<body>\n  <h1> One  <b>Pie</b>ce\n </h1><p>By<br>Oda</p>\
             <script>let a</script>&nbsp;end </body>",
        );
        let body = doc.root_element();
        assert_eq!(text_of(*body), "One Piece By Oda end");
        assert_eq!(data_of(*body), "let a");
        let h1 = body.descendants().find(|n| matches!(n.value(), Node::Element(e) if e.name() == "h1"));
        assert_eq!(own_text_of(h1.unwrap()), "One ce");
    }
}
