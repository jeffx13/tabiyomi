use std::sync::Arc;

use wasmi::Val;

use super::host_js::{AidokuJsRequest, AidokuJsResponse};
use super::host_net::AidokuNetResponse;
use super::interpreter::{AidokuInterpreter, Handlers};
use super::models::AidokuPicture;
use super::postcard::PostcardWriter;
use super::store::StoredValue;

const IMPORTS: &[(&str, &[(&str, &str)])] = &[
    ("canvas", &[
        ("copy_image", "iiffffffff>i"),
        ("draw_image", "iiffff>i"),
        ("draw_text", "iiifffiffff>i"),
        ("fill", "iiffff>i"),
        ("get_image", "i>i"),
        ("get_image_data", "i>i"),
        ("get_image_height", "i>f"),
        ("get_image_width", "i>f"),
        ("load_font", "ii>i"),
        ("new_context", "ff>i"),
        ("new_font", "ii>i"),
        ("new_image", "ii>i"),
        ("set_transform", "ifffff>i"),
        ("stroke", "iii>i"),
        ("system_font", "i>i"),
    ]),
    ("defaults", &[
        ("get", "ii>i"),
        ("set", "iiii>i"),
    ]),
    ("env", &[
        ("abort", ""),
        ("print", "ii"),
        ("send_partial_result", "i"),
        ("sleep", "i"),
    ]),
    ("html", &[
        ("add_class", "iii>i"),
        ("append", "iii>i"),
        ("attr", "iii>i"),
        ("base_uri", "i>i"),
        ("child_nodes", "i>i"),
        ("children", "i>i"),
        ("class_name", "i>i"),
        ("data", "i>i"),
        ("escape", "ii>i"),
        ("first", "i>i"),
        ("get", "ii>i"),
        ("has_attr", "iii>i"),
        ("has_class", "iii>i"),
        ("html", "i>i"),
        ("id", "i>i"),
        ("kind", "i>i"),
        ("last", "i>i"),
        ("next", "i>i"),
        ("outer_html", "i>i"),
        ("own_text", "i>i"),
        ("parent", "i>i"),
        ("parse", "iiii>i"),
        ("parse_fragment", "iiii>i"),
        ("prepend", "iii>i"),
        ("previous", "i>i"),
        ("remove", "i>i"),
        ("remove_attr", "iii>i"),
        ("remove_class", "iii>i"),
        ("select", "iii>i"),
        ("select_first", "iii>i"),
        ("set_attr", "iiiii>i"),
        ("set_html", "iii>i"),
        ("set_text", "iii>i"),
        ("siblings", "i>i"),
        ("size", "i>i"),
        ("tag_name", "i>i"),
        ("text", "i>i"),
        ("unescape", "ii>i"),
        ("untrimmed_text", "i>i"),
    ]),
    ("js", &[
        ("context_create", ">i"),
        ("context_eval", "iii>i"),
        ("context_eval_async", "iii>i"),
        ("context_get", "iii>i"),
        ("webview_add_user_script", "iiiii>i"),
        ("webview_create", ">i"),
        ("webview_delete_cookie", "iiiiiii>i"),
        ("webview_eval", "iii>i"),
        ("webview_eval_async", "iii>i"),
        ("webview_get_cookies", "i>i"),
        ("webview_load", "ii>i"),
        ("webview_load_html", "iiiii>i"),
        ("webview_set_rule_list", "iii>i"),
        ("webview_wait_for_load", "i>i"),
    ]),
    ("net", &[
        ("data_len", "i>i"),
        ("get_header", "iii>i"),
        ("get_image", "i>i"),
        ("get_status_code", "i>i"),
        ("get_url", "i>i"),
        ("html", "i>i"),
        ("init", "i>i"),
        ("read_data", "iii>i"),
        ("send", "i>i"),
        ("send_all", "ii>i"),
        ("set_body", "iii>i"),
        ("set_header", "iiiii>i"),
        ("set_rate_limit", "iii"),
        ("set_timeout", "id>i"),
        ("set_url", "iii>i"),
    ]),
    ("std", &[
        ("buffer_len", "i>i"),
        ("current_date", ">d"),
        ("destroy", "i"),
        ("parse_date", "iiiiiiii>d"),
        ("read_buffer", "iii>i"),
        ("utc_offset", ">l"),
    ]),
];

fn number(mut n: usize) -> Vec<u8> {
    let mut out = Vec::new();
    loop {
        let byte = (n & 0x7f) as u8;
        n >>= 7;
        if n == 0 {
            out.push(byte);
            return out;
        }
        out.push(byte | 0x80);
    }
}

fn name(text: &str) -> Vec<u8> {
    [number(text.len()), text.as_bytes().to_vec()].concat()
}

fn section(id: u8, items: &[Vec<u8>]) -> Vec<u8> {
    let body = [number(items.len()), items.concat()].concat();
    [vec![id], number(body.len()), body].concat()
}

fn types(letters: &str) -> Vec<u8> {
    let types: Vec<u8> = letters
        .chars()
        .map(|c| match c {
            'i' => 0x7f,
            'l' => 0x7e,
            'f' => 0x7d,
            _ => 0x7c,
        })
        .collect();
    [number(types.len()), types].concat()
}

fn module() -> Vec<u8> {
    let all: Vec<(&str, &str, &str)> = IMPORTS
        .iter()
        .flat_map(|(module, functions)| functions.iter().map(move |(f, t)| (*module, *f, *t)))
        .collect();
    let mut signatures = Vec::new();
    let mut imports = Vec::new();
    let mut exports = vec![[name("memory"), vec![2, 0]].concat()];
    for (i, (module, function, letters)) in all.iter().enumerate() {
        let (takes, gives) = letters.split_once('>').unwrap_or((letters, ""));
        signatures.push([vec![0x60], types(takes), types(gives)].concat());
        imports.push([name(module), name(function), vec![0], number(i)].concat());
        exports.push([name(&format!("{module}.{function}")), vec![0], number(i)].concat());
    }
    [
        b"\0asm\x01\0\0\0".to_vec(),
        section(1, &signatures),
        section(2, &imports),
        section(5, &[vec![0, 1]]),
        section(7, &exports),
    ]
    .concat()
}

pub(crate) struct Guest {
    pub source: AidokuInterpreter,
    free: usize,
    _runtime: tokio::runtime::Runtime,
}

impl Guest {
    pub fn handlers() -> Handlers {
        Handlers {
            net: Arc::new(|_| Box::pin(async { AidokuNetResponse::default() })),
            js: Arc::new(|_| Box::pin(async { AidokuJsResponse::default() })),
            draw: Arc::new(|_| Box::pin(async { Vec::new() })),
            print: Box::new(|_| {}),
            defaults: Box::new(|_| {}),
        }
    }

    pub fn new() -> Self {
        Self::with(Self::handlers())
    }

    pub fn with_js(
        answer: impl Fn(AidokuJsRequest) -> AidokuJsResponse + Send + Sync + 'static,
    ) -> Self {
        Self::with(Handlers {
            js: Arc::new(move |request| {
                let answer = answer(request);
                Box::pin(async move { answer })
            }),
            ..Self::handlers()
        })
    }

    pub fn with(handlers: Handlers) -> Self {
        let runtime = tokio::runtime::Runtime::new().unwrap();
        let source =
            AidokuInterpreter::create(&module(), "t".into(), handlers, runtime.handle().clone())
                .expect("a source may ask for all that Aidoku offers");
        Self {
            source,
            free: 8,
            _runtime: runtime,
        }
    }

    pub fn put(&mut self, text: &[u8]) -> [Val; 2] {
        let at = self.free;
        self.free += text.len();
        self.source.write(at, text);
        [Val::I32(at as i32), Val::I32(text.len() as i32)]
    }

    pub fn call(&mut self, function: &str, with: &[Val]) -> Val {
        self.source.call_import(function, with)
    }

    pub fn id(&mut self, function: &str, with: &[Val]) -> i32 {
        match self.call(function, with) {
            Val::I32(id) => id,
            other => panic!("{function} gave {other:?}"),
        }
    }

    pub fn with_texts(&mut self, function: &str, desc: i32, texts: &[&str]) -> i32 {
        let mut with = vec![Val::I32(desc)];
        for text in texts {
            with.extend(self.put(text.as_bytes()));
        }
        self.id(function, &with)
    }

    pub fn lay_down(&mut self, data: Vec<u8>) -> Val {
        let length = (data.len() as u32 + 8).to_le_bytes();
        let [at, _] = self.put(&[length.to_vec(), length.to_vec(), data].concat());
        at
    }

    pub fn number(&mut self, function: &str, desc: i32) -> f32 {
        match self.call(function, &[Val::I32(desc)]) {
            Val::F32(number) => number.into(),
            other => panic!("{function} gave {other:?}"),
        }
    }

    pub fn told(&mut self, function: &str, desc: i32) -> String {
        let text = self.id(function, &[Val::I32(desc)]);
        self.text(text)
    }

    pub fn bytes(&self, desc: i32) -> Vec<u8> {
        match self.source.stored(desc) {
            Some(StoredValue::Bytes(bytes)) => bytes.clone(),
            _ => panic!("{desc} holds no bytes"),
        }
    }

    pub fn text(&self, desc: i32) -> String {
        String::from_utf8(self.bytes(desc)).unwrap()
    }
}

#[test]
fn a_source_may_use_all_that_aidoku_offers() {
    let mut guest = Guest::new();
    let ahead = i64::from(chrono::Local::now().offset().local_minus_utc());
    assert!(matches!(guest.call("std.utc_offset", &[]), Val::I64(offset) if offset == -ahead));
}

#[test]
fn a_page_says_where_a_redirect_led() {
    let mut guest = Guest::with(Handlers {
        net: Arc::new(|_| {
            Box::pin(async {
                AidokuNetResponse {
                    status_code: 200,
                    url: "https://new.org/a/".into(),
                    body: b"<a href=b>".to_vec(),
                    ..Default::default()
                }
            })
        }),
        ..Guest::handlers()
    });
    let request = guest.id("net.init", &[Val::I32(0)]);
    guest.with_texts("net.set_url", request, &["https://old.org/"]);
    assert_eq!(guest.id("net.send", &[Val::I32(request)]), 0);
    assert_eq!(guest.told("net.get_url", request), "https://new.org/a/");
    let page = guest.id("net.html", &[Val::I32(request)]);
    let link = guest.with_texts("html.select_first", page, &["a"]);
    let link = guest.with_texts("html.attr", link, &["abs:href"]);
    assert_eq!(guest.text(link), "https://new.org/a/b");
}

fn handing_back(export: &str, params: &str, id: u8) -> AidokuInterpreter {
    let answer = [[9, 0, 0, 0].repeat(2), vec![id * 2]].concat();
    let wasm = [
        b"\0asm\x01\0\0\0".to_vec(),
        section(1, &[[vec![0x60], types(params), types("i")].concat()]),
        section(3, &[vec![0]]),
        section(5, &[vec![0, 1]]),
        section(7, &[
            [name("memory"), vec![2, 0]].concat(),
            [name(export), vec![0, 0]].concat(),
        ]),
        section(10, &[vec![4, 0, 0x41, 16, 0x0b]]),
        section(11, &[[vec![0, 0x41, 16, 0x0b], number(answer.len()), answer].concat()]),
    ]
    .concat();
    let runtime = tokio::runtime::Runtime::new().unwrap();
    AidokuInterpreter::create(&wasm, "t".into(), Guest::handlers(), runtime.handle().clone())
        .unwrap()
}

#[test]
fn a_source_hands_back_a_page_and_a_cover() {
    let picture = || AidokuPicture {
        status_code: 200,
        url: "https://x.org/1".into(),
        headers: Vec::new(),
        file: b"any".to_vec(),
    };
    let left = |source: &AidokuInterpreter| (0..9).any(|id| source.stored(id).is_some());

    let mut source = handing_back("process_page_image", "ii", 2);
    assert!(source.features.processes_pages && !source.features.processes_covers);
    let done = source.process_page_image(picture(), Some(&[("key".into(), "1".into())]));
    assert_eq!(done.unwrap(), b"any");
    assert!(!left(&source), "left behind");

    let mut source = handing_back("process_cover_image", "i", 1);
    assert!(source.features.processes_covers && !source.features.processes_pages);
    assert_eq!(source.process_cover_image(picture()).unwrap(), b"any");
    assert!(!left(&source), "left behind");
}

#[test]
fn a_page_picture_is_laid_out_as_aidoku_reads_it() {
    let mut w = PostcardWriter::new();
    AidokuPicture {
        status_code: 404,
        url: "u".into(),
        headers: vec![("a".into(), "b".into())],
        file: Vec::new(),
    }
    .to_postcard(&mut w, 3);
    assert_eq!(w.into_bytes(), [0x94, 3, 0, 1, 1, b'u', 1, 1, b'a', 1, b'b', 6]);
}
