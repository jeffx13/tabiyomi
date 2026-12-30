use std::collections::HashSet;
use std::sync::Arc;

use ego_tree::{NodeId, NodeRef, Tree};
use html5ever::tendril::StrTendril;
use html5ever::{ns, Attribute, LocalName, QualName};
use scraper::{ElementRef, Html, Node};
use wasmi::{Caller, Linker};

use super::memory;
use super::page_text::{data_of, is_data, own_text_of, text_of, untrimmed_text_of};
use super::selector;
use super::store::{HtmlDoc, HtmlNode, StoredValue};
use super::HostState;

pub(crate) fn link(linker: &mut Linker<HostState>) -> anyhow::Result<()> {
    linker.func_wrap(
        "html",
        "parse",
        |mut caller: Caller<'_, HostState>,
         html_ptr: i32,
         html_len: i32,
         base_ptr: i32,
         base_len: i32|
         -> i32 {
            let mem = caller.data().memory.unwrap();
            let html = match memory::read_string(mem, &caller, html_ptr, html_len) {
                Ok(s) => s,
                Err(_) => return -3,
            };
            let base_url = if base_len > 0 {
                memory::read_string(mem, &caller, base_ptr, base_len).ok()
            } else {
                None
            };
            store_document(&mut caller, &html, base_url)
        },
    )?;

    linker.func_wrap(
        "html",
        "parse_fragment",
        |mut caller: Caller<'_, HostState>,
         html_ptr: i32,
         html_len: i32,
         base_ptr: i32,
         base_len: i32|
         -> i32 {
            let mem = caller.data().memory.unwrap();
            let html = match memory::read_string(mem, &caller, html_ptr, html_len) {
                Ok(s) => s,
                Err(_) => return -3,
            };
            let base_url = if base_len > 0 {
                memory::read_string(mem, &caller, base_ptr, base_len).ok()
            } else {
                None
            };
            store_fragment(&mut caller, &html, base_url)
        },
    )?;

    linker.func_wrap(
        "html",
        "escape",
        |mut caller: Caller<'_, HostState>, text_ptr: i32, text_len: i32| -> i32 {
            let mem = caller.data().memory.unwrap();
            let text = match memory::read_string(mem, &caller, text_ptr, text_len) {
                Ok(s) => s,
                Err(_) => return -2,
            };
            store_text(&mut caller, html_escape(&text))
        },
    )?;

    linker.func_wrap(
        "html",
        "unescape",
        |mut caller: Caller<'_, HostState>, text_ptr: i32, text_len: i32| -> i32 {
            let mem = caller.data().memory.unwrap();
            let text = match memory::read_string(mem, &caller, text_ptr, text_len) {
                Ok(s) => s,
                Err(_) => return -2,
            };
            let unescaped = unescape(&text);
            caller
                .data_mut()
                .store
                .store(StoredValue::Bytes(unescaped.into_bytes()))
        },
    )?;

    linker.func_wrap(
        "html",
        "kind",
        |caller: Caller<'_, HostState>, desc: i32| -> i32 {
            match caller.data().store.get(desc) {
                Some(StoredValue::HtmlDocRoot(_)) => 7,
                Some(StoredValue::HtmlNode(n)) => {
                    let doc = n.doc.html.lock();
                    match doc.tree.get(n.id) {
                        Some(node) => match node.value() {
                            Node::Element(_) => 5,
                            Node::Comment(_) => 4,
                            Node::Text(_) if is_data(node) => 3,
                            Node::Text(_) => 2,
                            _ => 1,
                        },
                        None => 0,
                    }
                }
                Some(StoredValue::HtmlNodeList(_)) => 6,
                Some(_) => 0,
                None => -1,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "child_nodes",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let list = match caller.data().store.get(desc) {
                Some(StoredValue::HtmlDocRoot(doc)) => {
                    let root = doc.html.lock().tree.root().id();
                    children_of(doc.clone(), root)
                }
                Some(StoredValue::HtmlNode(n)) => children_of(n.doc.clone(), n.id),
                _ => return -1,
            };
            caller
                .data_mut()
                .store
                .store(StoredValue::HtmlNodeList(list))
        },
    )?;

    linker.func_wrap(
        "html",
        "children",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let list = match caller.data().store.get(desc) {
                Some(StoredValue::HtmlDocRoot(doc)) => {
                    let root = doc.html.lock().tree.root().id();
                    element_children_of(doc.clone(), root)
                }
                Some(StoredValue::HtmlNode(n)) => element_children_of(n.doc.clone(), n.id),
                Some(StoredValue::HtmlNodeList(list)) => {
                    let mut out = Vec::new();
                    for n in list.clone() {
                        out.extend(element_children_of(n.doc.clone(), n.id));
                    }
                    out
                }
                _ => return -1,
            };
            caller
                .data_mut()
                .store
                .store(StoredValue::HtmlNodeList(list))
        },
    )?;

    linker.func_wrap(
        "html",
        "has_attr",
        |caller: Caller<'_, HostState>, desc: i32, attr_ptr: i32, attr_len: i32| -> i32 {
            let node = match html_node(&caller, desc) {
                Some(n) => n,
                None => return -1,
            };
            let mem = caller.data().memory.unwrap();
            let name = match memory::read_string(mem, &caller, attr_ptr, attr_len) {
                Ok(s) => s,
                Err(_) => return -1,
            };
            let doc = node.doc.html.lock();
            match element_of(&doc, node.id) {
                Some(el) => {
                    if el.attr(&name).is_some() {
                        1
                    } else {
                        0
                    }
                }
                None => -1,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "set_attr",
        |caller: Caller<'_, HostState>,
         desc: i32,
         attr_ptr: i32,
         attr_len: i32,
         val_ptr: i32,
         val_len: i32|
         -> i32 {
            let mem = caller.data().memory.unwrap();
            let Ok(name) = memory::read_string(mem, &caller, attr_ptr, attr_len) else {
                return -2;
            };
            let Ok(value) = memory::read_string(mem, &caller, val_ptr, val_len) else {
                return -2;
            };
            change_attr(&caller, desc, &name, |_| Some(value).filter(|v| !v.is_empty()))
        },
    )?;

    linker.func_wrap(
        "html",
        "remove_attr",
        |caller: Caller<'_, HostState>, desc: i32, attr_ptr: i32, attr_len: i32| -> i32 {
            let mem = caller.data().memory.unwrap();
            match memory::read_string(mem, &caller, attr_ptr, attr_len) {
                Ok(name) => change_attr(&caller, desc, &name, |_| None),
                Err(_) => -2,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "set_text",
        |caller: Caller<'_, HostState>, desc: i32, ptr: i32, len: i32| -> i32 {
            let node = match html_node(&caller, desc) {
                Some(n) => n,
                None => return -1,
            };
            let mem = caller.data().memory.unwrap();
            let text = match memory::read_string(mem, &caller, ptr, len) {
                Ok(s) => s,
                Err(_) => return -1,
            };
            let mut doc = node.doc.html.lock();
            detach_children(&mut doc.tree, node.id);
            doc.tree
                .get_mut(node.id)
                .unwrap()
                .append(Node::Text(scraper::node::Text { text: text.into() }));
            0
        },
    )?;

    linker.func_wrap(
        "html",
        "set_html",
        |caller: Caller<'_, HostState>, desc: i32, ptr: i32, len: i32| -> i32 {
            let Some(node) = html_node(&caller, desc) else { return -1 };
            detach_children(&mut node.doc.html.lock().tree, node.id);
            if len == 0 {
                return 0;
            }
            insert_html(&caller, desc, ptr, len, false)
        },
    )?;

    linker.func_wrap(
        "html",
        "prepend",
        |caller: Caller<'_, HostState>, desc: i32, ptr: i32, len: i32| -> i32 {
            insert_html(&caller, desc, ptr, len, true)
        },
    )?;

    linker.func_wrap(
        "html",
        "append",
        |caller: Caller<'_, HostState>, desc: i32, ptr: i32, len: i32| -> i32 {
            insert_html(&caller, desc, ptr, len, false)
        },
    )?;

    linker.func_wrap(
        "html",
        "base_uri",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let uri = match caller.data().store.get(desc) {
                Some(StoredValue::HtmlDocRoot(doc)) => doc.base_url.clone(),
                Some(StoredValue::HtmlNode(n)) => n.doc.base_url.clone(),
                _ => None,
            };
            caller
                .data_mut()
                .store
                .store(StoredValue::Bytes(uri.unwrap_or_default().into_bytes()))
        },
    )?;

    linker.func_wrap(
        "html",
        "own_text",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let node = match html_node(&caller, desc) {
                Some(n) => n,
                None => return -1,
            };
            let doc = node.doc.html.lock();
            let text = doc.tree.get(node.id).map(own_text_of).unwrap_or_default();
            caller
                .data_mut()
                .store
                .store(StoredValue::Bytes(text.into_bytes()))
        },
    )?;

    linker.func_wrap(
        "html",
        "data",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let Some(node) = html_node(&caller, desc) else { return -1 };
            let doc = node.doc.html.lock();
            let text = doc.tree.get(node.id).and_then(|at| match at.value() {
                Node::Element(_) | Node::Document | Node::Fragment => Some(data_of(at)),
                Node::Comment(comment) => Some(comment.to_string()),
                Node::Text(text) if is_data(at) => Some(text.to_string()),
                _ => None,
            });
            drop(doc);
            match text {
                Some(text) => store_text(&mut caller, text),
                None => -1,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "id",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let node = match html_node(&caller, desc) {
                Some(n) => n,
                None => return -1,
            };
            let doc = node.doc.html.lock();
            let id = element_of(&doc, node.id)
                .and_then(|e| e.value().id())
                .unwrap_or("")
                .to_string();
            caller
                .data_mut()
                .store
                .store(StoredValue::Bytes(id.into_bytes()))
        },
    )?;

    linker.func_wrap(
        "html",
        "tag_name",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let node = match html_node(&caller, desc) {
                Some(n) => n,
                None => return -1,
            };
            let doc = node.doc.html.lock();
            let name = element_of(&doc, node.id)
                .map(|e| e.value().name().to_string())
                .unwrap_or_default();
            caller
                .data_mut()
                .store
                .store(StoredValue::Bytes(name.into_bytes()))
        },
    )?;

    linker.func_wrap(
        "html",
        "class_name",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let node = match html_node(&caller, desc) {
                Some(n) => n,
                None => return -1,
            };
            let doc = node.doc.html.lock();
            let classes = element_of(&doc, node.id)
                .map(|e| e.value().classes().collect::<Vec<_>>().join(" "))
                .unwrap_or_default();
            caller
                .data_mut()
                .store
                .store(StoredValue::Bytes(classes.into_bytes()))
        },
    )?;

    linker.func_wrap(
        "html",
        "has_class",
        |caller: Caller<'_, HostState>, desc: i32, class_ptr: i32, class_len: i32| -> i32 {
            let node = match html_node(&caller, desc) {
                Some(n) => n,
                None => return -1,
            };
            let mem = caller.data().memory.unwrap();
            let class = match memory::read_string(mem, &caller, class_ptr, class_len) {
                Ok(s) => s,
                Err(_) => return -1,
            };
            let doc = node.doc.html.lock();
            match element_of(&doc, node.id) {
                Some(e) => {
                    if e.value().classes().any(|c| c == class) {
                        1
                    } else {
                        0
                    }
                }
                None => -1,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "add_class",
        |caller: Caller<'_, HostState>, desc: i32, class_ptr: i32, class_len: i32| -> i32 {
            let mem = caller.data().memory.unwrap();
            let Ok(class) = memory::read_string(mem, &caller, class_ptr, class_len) else {
                return -2;
            };
            change_attr(&caller, desc, "class", |classes| {
                let classes = classes.unwrap_or_default();
                Some(if classes.split_whitespace().any(|c| c == class) {
                    classes.to_string()
                } else {
                    format!("{classes} {class}").trim_start().to_string()
                })
            })
        },
    )?;

    linker.func_wrap(
        "html",
        "remove_class",
        |caller: Caller<'_, HostState>, desc: i32, class_ptr: i32, class_len: i32| -> i32 {
            let mem = caller.data().memory.unwrap();
            let Ok(class) = memory::read_string(mem, &caller, class_ptr, class_len) else {
                return -2;
            };
            change_attr(&caller, desc, "class", |classes| {
                let left: Vec<_> = classes?.split_whitespace().filter(|c| *c != class).collect();
                Some(left.join(" ")).filter(|left| !left.is_empty())
            })
        },
    )?;

    linker.func_wrap(
        "html",
        "first",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            match caller.data().store.get(desc) {
                Some(StoredValue::HtmlNodeList(list)) => match list.first().cloned() {
                    Some(n) => caller.data_mut().store.store(StoredValue::HtmlNode(n)),
                    None => -5,
                },
                _ => -5,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "last",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            match caller.data().store.get(desc) {
                Some(StoredValue::HtmlNodeList(list)) => match list.last().cloned() {
                    Some(n) => caller.data_mut().store.store(StoredValue::HtmlNode(n)),
                    None => -5,
                },
                _ => -5,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "get",
        |mut caller: Caller<'_, HostState>, desc: i32, index: i32| -> i32 {
            match caller.data().store.get(desc) {
                Some(StoredValue::HtmlNodeList(list)) => {
                    if index >= 0 && (index as usize) < list.len() {
                        let n = list[index as usize].clone();
                        caller.data_mut().store.store(StoredValue::HtmlNode(n))
                    } else {
                        -5
                    }
                }
                _ => -5,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "size",
        |caller: Caller<'_, HostState>, desc: i32| -> i32 {
            match caller.data().store.get(desc) {
                Some(StoredValue::HtmlNodeList(list)) => list.len() as i32,
                _ => -1,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "parent",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let node = match html_node(&caller, desc) {
                Some(n) => n,
                None => return -5,
            };
            let parent_id = {
                let doc = node.doc.html.lock();
                doc.tree
                    .get(node.id)
                    .and_then(|n| n.parent())
                    .map(|p| p.id())
            };
            match parent_id {
                Some(id) => caller
                    .data_mut()
                    .store
                    .store(StoredValue::HtmlNode(HtmlNode { doc: node.doc, id })),
                None => -5,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "siblings",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let Some(node) = html_node(&caller, desc) else { return -1 };
            let list = {
                let doc = node.doc.html.lock();
                let Some(at) = doc.tree.get(node.id) else { return -5 };
                let elements = at.value().is_element();
                at.parent()
                    .into_iter()
                    .flat_map(|parent| parent.children())
                    .filter(|c| c.id() != node.id && (!elements || c.value().is_element()))
                    .map(|c| HtmlNode {
                        doc: node.doc.clone(),
                        id: c.id(),
                    })
                    .collect::<Vec<_>>()
            };
            caller
                .data_mut()
                .store
                .store(StoredValue::HtmlNodeList(list))
        },
    )?;

    linker.func_wrap(
        "html",
        "next",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let Some(node) = html_node(&caller, desc) else { return -1 };
            let found = {
                let doc = node.doc.html.lock();
                doc.tree.get(node.id).and_then(|at| {
                    std::iter::successors(at.next_sibling(), |at| at.next_sibling())
                        .find(|next| !at.value().is_element() || next.value().is_element())
                        .map(|next| next.id())
                })
            };
            match found {
                Some(id) => caller
                    .data_mut()
                    .store
                    .store(StoredValue::HtmlNode(HtmlNode { doc: node.doc, id })),
                None => -5,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "previous",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let Some(node) = html_node(&caller, desc) else { return -1 };
            let found = {
                let doc = node.doc.html.lock();
                doc.tree.get(node.id).and_then(|at| {
                    std::iter::successors(at.prev_sibling(), |at| at.prev_sibling())
                        .find(|next| !at.value().is_element() || next.value().is_element())
                        .map(|next| next.id())
                })
            };
            match found {
                Some(id) => caller
                    .data_mut()
                    .store
                    .store(StoredValue::HtmlNode(HtmlNode { doc: node.doc, id })),
                None => -5,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "attr",
        |mut caller: Caller<'_, HostState>, desc: i32, key_ptr: i32, key_len: i32| -> i32 {
            let mem = caller.data().memory.unwrap();
            let key = match memory::read_string(mem, &caller, key_ptr, key_len) {
                Ok(s) => s,
                Err(_) => return -5,
            };
            let node = match caller.data().store.get(desc) {
                Some(StoredValue::HtmlNode(n)) => n.clone(),
                Some(StoredValue::HtmlNodeList(l)) => match l.first().cloned() {
                    Some(n) => n,
                    None => return -5,
                },
                _ => return -5,
            };
            let doc = node.doc.html.lock();
            let el = match element_of(&doc, node.id) {
                Some(e) => e,
                None => return -5,
            };
            let (raw_key, is_abs) = match key.strip_prefix("abs:") {
                Some(k) => (k, true),
                None => (key.as_str(), false),
            };
            let value = el.attr(raw_key).map(|v| {
                if is_abs {
                    resolve_absolute_url(node.doc.base_url.as_deref(), v)
                } else {
                    v.to_string()
                }
            });
            drop(doc);
            match value {
                Some(v) => caller
                    .data_mut()
                    .store
                    .store(StoredValue::Bytes(v.into_bytes())),
                None => -5,
            }
        },
    )?;

    linker.func_wrap(
        "html",
        "outer_html",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            told(&mut caller, desc, "\n", |doc, at| markup_of(doc, at, true))
        },
    )?;

    linker.func_wrap(
        "html",
        "remove",
        |caller: Caller<'_, HostState>, desc: i32| -> i32 {
            let nodes = nodes_of(&caller, desc);
            if nodes.is_empty() && caller.data().store.get(desc).is_none() {
                return -1;
            }
            for node in nodes {
                if let Some(mut at) = node.doc.html.lock().tree.get_mut(node.id) {
                    at.detach();
                }
            }
            0
        },
    )?;

    linker.func_wrap(
        "html",
        "select",
        |mut caller: Caller<'_, HostState>, desc: i32, query_ptr: i32, query_len: i32| -> i32 {
            let mem = caller.data().memory.unwrap();
            let query = match memory::read_string(mem, &caller, query_ptr, query_len) {
                Ok(s) => s,
                Err(_) => return -4,
            };
            let roots = nodes_of(&caller, desc);
            if roots.is_empty() {
                return -5;
            }
            let mut out = Vec::new();
            let mut seen = HashSet::new();
            for root in roots {
                let doc = root.doc.html.lock();
                for id in selector::select(&doc, root.id, &query) {
                    if seen.insert((Arc::as_ptr(&root.doc), id)) {
                        out.push(HtmlNode {
                            doc: root.doc.clone(),
                            id,
                        });
                    }
                }
            }
            caller
                .data_mut()
                .store
                .store(StoredValue::HtmlNodeList(out))
        },
    )?;

    linker.func_wrap(
        "html",
        "select_first",
        |mut caller: Caller<'_, HostState>, desc: i32, query_ptr: i32, query_len: i32| -> i32 {
            let mem = caller.data().memory.unwrap();
            let query = match memory::read_string(mem, &caller, query_ptr, query_len) {
                Ok(s) => s,
                Err(_) => return -4,
            };
            let roots = nodes_of(&caller, desc);
            for root in roots {
                let found = {
                    let doc = root.doc.html.lock();
                    selector::select_first(&doc, root.id, &query)
                };
                if let Some(id) = found {
                    return caller
                        .data_mut()
                        .store
                        .store(StoredValue::HtmlNode(HtmlNode { doc: root.doc, id }));
                }
            }
            -5
        },
    )?;

    linker.func_wrap(
        "html",
        "text",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            told(&mut caller, desc, " ", |_, at| text_of(at))
        },
    )?;

    linker.func_wrap(
        "html",
        "untrimmed_text",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            told(&mut caller, desc, " ", |_, at| untrimmed_text_of(at))
        },
    )?;

    linker.func_wrap(
        "html",
        "html",
        |mut caller: Caller<'_, HostState>, desc: i32| -> i32 {
            told(&mut caller, desc, "\n", |doc, at| markup_of(doc, at, false))
        },
    )?;

    Ok(())
}

pub(crate) fn store_document(
    caller: &mut Caller<'_, HostState>,
    html: &str,
    base_url: Option<String>,
) -> i32 {
    let doc = Arc::new(HtmlDoc {
        html: parking_lot::Mutex::new(Html::parse_document(html)),
        base_url,
    });
    caller.data_mut().store.store(StoredValue::HtmlDocRoot(doc))
}

pub(crate) fn store_fragment(
    caller: &mut Caller<'_, HostState>,
    html: &str,
    base_url: Option<String>,
) -> i32 {
    let doc = Arc::new(HtmlDoc {
        html: parking_lot::Mutex::new(parse_fragment_in_template(html)),
        base_url,
    });
    caller.data_mut().store.store(StoredValue::HtmlDocRoot(doc))
}

fn parse_fragment_in_template(html: &str) -> Html {
    use html5ever::tendril::TendrilSink;
    use html5ever::{local_name, ns, QualName};
    html5ever::driver::parse_fragment(
        scraper::HtmlTreeSink::new(Html::new_fragment()),
        Default::default(),
        QualName::new(None, ns!(html), local_name!("template")),
        Vec::new(),
        false,
    )
    .one(html)
}

fn html_escape(text: &str) -> String {
    text.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&#39;")
}

fn unescape(text: &str) -> String {
    if !text.contains('&') {
        return text.to_string();
    }
    let frag = Html::parse_fragment(&text.replace('<', "&lt;"));
    frag.root_element().text().collect()
}

fn html_node(caller: &Caller<'_, HostState>, desc: i32) -> Option<HtmlNode> {
    match caller.data().store.get(desc)? {
        StoredValue::HtmlNode(n) => Some(n.clone()),
        StoredValue::HtmlDocRoot(doc) => {
            let root = doc.html.lock().tree.root().id();
            Some(HtmlNode {
                doc: doc.clone(),
                id: root,
            })
        }
        StoredValue::HtmlNodeList(list) => list.first().cloned(),
        _ => None,
    }
}

fn nodes_of(caller: &Caller<'_, HostState>, desc: i32) -> Vec<HtmlNode> {
    match caller.data().store.get(desc) {
        Some(StoredValue::HtmlDocRoot(doc)) => {
            let root = doc.html.lock().tree.root().id();
            let node = HtmlNode {
                doc: doc.clone(),
                id: root,
            };
            vec![node]
        }
        Some(StoredValue::HtmlNode(n)) => vec![n.clone()],
        Some(StoredValue::HtmlNodeList(list)) => list.clone(),
        _ => Vec::new(),
    }
}

fn told(
    caller: &mut Caller<'_, HostState>,
    desc: i32,
    between: &str,
    say: fn(&Html, NodeRef<Node>) -> String,
) -> i32 {
    if caller.data().store.get(desc).is_none() {
        return -1;
    }
    let said: Vec<_> = nodes_of(caller, desc)
        .iter()
        .filter_map(|node| {
            let doc = node.doc.html.lock();
            doc.tree.get(node.id).map(|at| say(&doc, at))
        })
        .collect();
    store_text(caller, said.join(between))
}

fn store_text(caller: &mut Caller<'_, HostState>, text: String) -> i32 {
    caller
        .data_mut()
        .store
        .store(StoredValue::Bytes(text.into_bytes()))
}

fn markup_of(doc: &Html, at: NodeRef<Node>, outer: bool) -> String {
    match (ElementRef::wrap(at), at.value()) {
        (Some(element), _) if outer => element.html(),
        (Some(element), _) => element.inner_html(),
        (None, Node::Document | Node::Fragment) => doc.html(),
        (None, Node::Text(text)) => html_escape(text),
        (None, Node::Comment(comment)) => format!("<!--{}-->", &**comment),
        _ => String::new(),
    }
}

fn change_attr(
    caller: &Caller<'_, HostState>,
    desc: i32,
    name: &str,
    change: impl FnOnce(Option<&str>) -> Option<String>,
) -> i32 {
    let Some(node) = html_node(caller, desc) else { return -1 };
    let mut doc = node.doc.html.lock();
    let Some(mut at) = doc.tree.get_mut(node.id) else { return -1 };
    let Node::Element(element) = at.value() else { return -1 };
    let name = QualName::new(None, ns!(), LocalName::from(name.to_ascii_lowercase()));
    let changed = change(element.attr(&name.local));
    let mut attributes: Vec<_> = std::mem::take(&mut element.attrs)
        .into_iter()
        .filter(|(kept, _)| *kept != name)
        .map(|(name, value)| Attribute {
            name,
            value: StrTendril::from(&*value),
        })
        .collect();
    attributes.extend(changed.map(|value| Attribute {
        name,
        value: value.into(),
    }));
    *element = scraper::node::Element::new(element.name.clone(), attributes);
    0
}

fn element_of<'a>(doc: &'a Html, id: NodeId) -> Option<ElementRef<'a>> {
    ElementRef::wrap(doc.tree.get(id)?)
}

fn children_of(doc: Arc<HtmlDoc>, id: NodeId) -> Vec<HtmlNode> {
    let d = doc.html.lock();
    let ids: Vec<_> = d
        .tree
        .get(id)
        .map(|n| n.children().map(|c| c.id()).collect())
        .unwrap_or_default();
    drop(d);
    ids.into_iter()
        .map(|id| HtmlNode {
            doc: doc.clone(),
            id,
        })
        .collect()
}

fn element_children_of(doc: Arc<HtmlDoc>, id: NodeId) -> Vec<HtmlNode> {
    let d = doc.html.lock();
    let ids: Vec<_> = d
        .tree
        .get(id)
        .map(|n| {
            n.children()
                .filter(|c| ElementRef::wrap(*c).is_some())
                .map(|c| c.id())
                .collect()
        })
        .unwrap_or_default();
    drop(d);
    ids.into_iter()
        .map(|id| HtmlNode {
            doc: doc.clone(),
            id,
        })
        .collect()
}

fn detach_children(tree: &mut Tree<Node>, id: NodeId) {
    let child_ids: Vec<_> = tree
        .get(id)
        .map(|n| n.children().map(|c| c.id()).collect())
        .unwrap_or_default();
    for c in child_ids {
        if let Some(mut nm) = tree.get_mut(c) {
            nm.detach();
        }
    }
}

fn insert_html(
    caller: &Caller<'_, HostState>,
    desc: i32,
    ptr: i32,
    len: i32,
    prepend: bool,
) -> i32 {
    let Some(node) = html_node(caller, desc) else { return -1 };
    let mem = caller.data().memory.unwrap();
    let Ok(html) = memory::read_string(mem, caller, ptr, len) else { return -2 };
    let fragment = parse_fragment_in_template(&html);
    let tree = &mut node.doc.html.lock().tree;
    let mut parsed = tree.extend_tree(fragment.tree);
    let root = parsed.first_child().map(|root| root.id());
    let (Some(root), Some(mut at)) = (root, tree.get_mut(node.id)) else { return -1 };
    if prepend {
        at.reparent_from_id_prepend(root);
    } else {
        at.reparent_from_id_append(root);
    }
    0
}

fn resolve_absolute_url(base: Option<&str>, val: &str) -> String {
    if val.starts_with("http://") || val.starts_with("https://") {
        return val.to_string();
    }
    if let Some(base) = base {
        if let Ok(b) = url::Url::parse(base) {
            if let Ok(joined) = b.join(val) {
                return joined.to_string();
            }
        }
    }
    val.to_string()
}

#[cfg(test)]
mod tests {
    use wasmi::Val::I32;

    use super::*;
    use crate::aidoku_wasm::guest::Guest;

    #[test]
    fn unescape_decodes_named_and_numeric_references() {
        assert_eq!(unescape("a&nbsp;b &#8217; &hellip; &amp;lt;"), "a\u{a0}b \u{2019} \u{2026} &lt;");
        assert_eq!(unescape("1 < 2 &gt; 0"), "1 < 2 > 0");
        assert_eq!(unescape("plain"), "plain");
    }

    fn page_with(page: &str, query: &str) -> (Guest, i32, i32) {
        let mut guest = Guest::new();
        let with = [guest.put(page.as_bytes()), guest.put(b"https://x.org/")].concat();
        let page = guest.id("html.parse", &with);
        let found = guest.with_texts("html.select", page, &[query]);
        (guest, page, found)
    }

    #[test]
    fn a_changed_element_is_found_and_read_as_changed() {
        let (mut guest, page, list) = page_with("<p title=a id=x class='b c'>one</p>", "p");
        let p = guest.id("html.first", &[I32(list)]);
        assert_eq!(guest.told("html.id", p), "x");
        for (name, value) in [("id", "y"), ("data-src", "1.jpg"), ("alt", "z"), ("title", "")] {
            assert_eq!(guest.with_texts("html.set_attr", p, &[name, value]), 0);
        }
        assert_eq!(guest.with_texts("html.add_class", p, &["d"]), 0);
        assert_eq!(guest.with_texts("html.remove_class", p, &["b"]), 0);
        assert_eq!(guest.told("html.id", p), "y");
        assert_eq!(guest.told("html.class_name", p), "c d");
        assert_eq!(guest.with_texts("html.has_attr", p, &["title"]), 0);
        let source = guest.with_texts("html.attr", p, &["abs:data-src"]);
        assert_eq!(guest.text(source), "https://x.org/1.jpg");
        assert!(guest.with_texts("html.select_first", page, &["p#y.d[alt=z]"]) > 0);
    }

    #[test]
    fn markup_put_into_an_element_is_all_that_comes() {
        let (mut guest, _, list) = page_with("<div><i>1</i></div>", "div");
        let div = guest.id("html.first", &[I32(list)]);
        guest.with_texts("html.append", div, &["<b>2</b>x"]);
        guest.with_texts("html.prepend", div, &["<b>0</b>y"]);
        assert_eq!(guest.told("html.html", div), "<b>0</b>y<i>1</i><b>2</b>x");
        guest.with_texts("html.set_html", div, &["<u>3</u>"]);
        assert_eq!(guest.told("html.outer_html", div), "<div><u>3</u></div>");
    }

    #[test]
    fn a_list_answers_for_all_in_it() {
        let (mut guest, page, list) = page_with(
            "<body><p>a <b>b</b></p><p>c</p><script>let d</script></body>",
            "p",
        );
        assert_eq!(guest.told("html.html", list), "a <b>b</b>\nc");
        assert_eq!(guest.told("html.outer_html", list), "<p>a <b>b</b></p>\n<p>c</p>");
        assert_eq!(guest.told("html.text", list), "a b c");
        assert_eq!(guest.told("html.data", page), "let d");
        assert_eq!(guest.id("html.remove", &[I32(list)]), 0);
        assert_eq!(guest.told("html.text", page), "");
        assert_eq!(guest.id("html.size", &[I32(99)]), -1);
    }

    #[test]
    fn a_text_has_texts_beside_it() {
        let (mut guest, _, list) = page_with("<p>a<b>b</b>c<i>d</i></p>", "p");
        let p = guest.id("html.first", &[I32(list)]);
        let nodes = guest.id("html.child_nodes", &[I32(p)]);
        let a = guest.id("html.get", &[I32(nodes), I32(0)]);
        let b = guest.id("html.next", &[I32(a)]);
        assert_eq!(guest.told("html.outer_html", b), "<b>b</b>");
        let i = guest.id("html.next", &[I32(b)]);
        assert_eq!(guest.told("html.untrimmed_text", i), "d");
        let c = guest.id("html.get", &[I32(nodes), I32(2)]);
        assert_eq!(guest.told("html.untrimmed_text", c), "c");
        let beside = guest.id("html.siblings", &[I32(c)]);
        assert_eq!(guest.id("html.size", &[I32(beside)]), 3);
    }

    #[test]
    fn fragment_keeps_table_cells() {
        let doc = parse_fragment_in_template("<td>x</td>");
        let sel = scraper::Selector::parse("td").unwrap();
        assert_eq!(doc.select(&sel).count(), 1);
    }
}
