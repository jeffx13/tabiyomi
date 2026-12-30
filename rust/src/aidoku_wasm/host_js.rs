use std::sync::Arc;

use flutter_rust_bridge::DartFnFuture;
use wasmi::{Caller, Linker};

use super::host_net::{prepare_request, AidokuNetRequest};
use super::memory;
use super::postcard::PostcardWriter;
use super::store::StoredValue;
use super::HostState;

const MISSING_RESULT: i32 = -1;
const INVALID_CONTEXT: i32 = -2;
const INVALID_STRING: i32 = -3;
const INVALID_HANDLER: i32 = -4;
const INVALID_REQUEST: i32 = -5;
const INVALID_RULE_LIST: i32 = -6;
const MISSING_COOKIE: i32 = -8;

#[derive(Debug, Clone)]
pub struct AidokuJsRequest {
    pub id: i32,
    pub action: AidokuJsAction,
}

#[derive(Debug, Clone)]
pub enum AidokuJsAction {
    CreateContext,
    Evaluate(String),
    EvaluateAsync(String),
    GetProperty(String),
    DestroyContext,
    CreateWebView,
    SetRuleList(String),
    Load(AidokuNetRequest),
    LoadHtml {
        html: String,
        base_url: Option<String>,
    },
    WaitForLoad,
    EvaluateInPage(String),
    EvaluateAsyncInPage(String),
    AddUserScript {
        source: String,
        at_document_end: bool,
        for_main_frame_only: bool,
    },
    GetCookies,
    DeleteCookie {
        name: String,
        value: Option<String>,
        domain: Option<String>,
    },
    DeleteAllCookies,
    DestroyWebView,
}

#[derive(Debug, Clone, Default)]
pub struct AidokuJsResponse {
    pub result: Option<String>,
    pub cookies: Vec<AidokuCookie>,
    pub error: Option<String>,
}

#[derive(Debug, Clone)]
pub struct AidokuCookie {
    pub name: String,
    pub value: String,
    pub expires: Option<i64>,
    pub domain: String,
    pub path: String,
    pub secure: bool,
    pub http_only: bool,
}

pub(crate) type JsHandler =
    Arc<dyn Fn(AidokuJsRequest) -> DartFnFuture<AidokuJsResponse> + Send + Sync + 'static>;

pub(crate) fn ask(
    caller: &mut Caller<'_, HostState>,
    id: i32,
    action: AidokuJsAction,
) -> Result<AidokuJsResponse, ()> {
    let state = caller.data();
    let answer = (state.handlers.js)(AidokuJsRequest { id, action });
    let answer = state.tokio_handle.block_on(answer);
    match answer.error {
        Some(error) => {
            caller.data_mut().last_error = Some(error).filter(|e| !e.is_empty());
            Err(())
        }
        None => Ok(answer),
    }
}

fn text(caller: &Caller<'_, HostState>, ptr: i32, len: i32) -> Option<String> {
    if len <= 0 {
        return None;
    }
    memory::read_string(caller.data().memory?, caller, ptr, len).ok()
}

fn is_context(caller: &Caller<'_, HostState>, id: i32) -> bool {
    matches!(caller.data().store.get(id), Some(StoredValue::JsContext))
}

fn is_web_view(caller: &Caller<'_, HostState>, id: i32) -> bool {
    matches!(caller.data().store.get(id), Some(StoredValue::WebView))
}

fn done(caller: &mut Caller<'_, HostState>, id: i32, action: AidokuJsAction, failure: i32) -> i32 {
    match ask(caller, id, action) {
        Ok(_) => 0,
        Err(()) => failure,
    }
}

fn result_of(caller: &mut Caller<'_, HostState>, id: i32, action: AidokuJsAction) -> i32 {
    match ask(caller, id, action) {
        Ok(AidokuJsResponse {
            result: Some(result),
            ..
        }) => caller
            .data_mut()
            .store
            .store(StoredValue::Bytes(result.into_bytes())),
        _ => MISSING_RESULT,
    }
}

pub(crate) fn link(linker: &mut Linker<HostState>) -> anyhow::Result<()> {
    linker.func_wrap("js", "context_create", |mut caller: Caller<'_, HostState>| -> i32 {
        let id = caller.data_mut().store.store(StoredValue::JsContext);
        done(&mut caller, id, AidokuJsAction::CreateContext, 0);
        id
    })?;

    type OfScript = fn(String) -> AidokuJsAction;
    let in_context: [(&str, OfScript); 3] = [
        ("context_eval", AidokuJsAction::Evaluate),
        ("context_eval_async", AidokuJsAction::EvaluateAsync),
        ("context_get", AidokuJsAction::GetProperty),
    ];
    for (name, action) in in_context {
        linker.func_wrap(
            "js",
            name,
            move |mut caller: Caller<'_, HostState>, id: i32, ptr: i32, len: i32| -> i32 {
                if !is_context(&caller, id) {
                    return INVALID_CONTEXT;
                }
                match text(&caller, ptr, len) {
                    Some(script) => result_of(&mut caller, id, action(script)),
                    None => INVALID_STRING,
                }
            },
        )?;
    }

    linker.func_wrap("js", "webview_create", |mut caller: Caller<'_, HostState>| -> i32 {
        let id = caller.data_mut().store.store(StoredValue::WebView);
        done(&mut caller, id, AidokuJsAction::CreateWebView, 0);
        id
    })?;

    let in_page: [(&str, OfScript); 2] = [
        ("webview_eval", AidokuJsAction::EvaluateInPage),
        ("webview_eval_async", AidokuJsAction::EvaluateAsyncInPage),
    ];
    for (name, action) in in_page {
        linker.func_wrap(
            "js",
            name,
            move |mut caller: Caller<'_, HostState>, id: i32, ptr: i32, len: i32| -> i32 {
                if !is_web_view(&caller, id) {
                    return INVALID_HANDLER;
                }
                match text(&caller, ptr, len) {
                    Some(script) => result_of(&mut caller, id, action(script)),
                    None => INVALID_STRING,
                }
            },
        )?;
    }

    linker.func_wrap(
        "js",
        "webview_set_rule_list",
        |mut caller: Caller<'_, HostState>, id: i32, ptr: i32, len: i32| -> i32 {
            if !is_web_view(&caller, id) {
                return INVALID_HANDLER;
            }
            match text(&caller, ptr, len) {
                Some(rules) => {
                    done(&mut caller, id, AidokuJsAction::SetRuleList(rules), INVALID_RULE_LIST)
                }
                None => INVALID_STRING,
            }
        },
    )?;

    linker.func_wrap(
        "js",
        "webview_load",
        |mut caller: Caller<'_, HostState>, id: i32, request: i32| -> i32 {
            if !is_web_view(&caller, id) {
                return INVALID_HANDLER;
            }
            match prepare_request(&caller, request) {
                Ok(request) => {
                    done(&mut caller, id, AidokuJsAction::Load(request), INVALID_REQUEST)
                }
                Err(_) => INVALID_REQUEST,
            }
        },
    )?;

    linker.func_wrap(
        "js",
        "webview_load_html",
        |mut caller: Caller<'_, HostState>,
         id: i32,
         html_ptr: i32,
         html_len: i32,
         url_ptr: i32,
         url_len: i32|
         -> i32 {
            if !is_web_view(&caller, id) {
                return INVALID_HANDLER;
            }
            let Some(html) = text(&caller, html_ptr, html_len) else {
                return INVALID_STRING;
            };
            let base_url = text(&caller, url_ptr, url_len);
            done(&mut caller, id, AidokuJsAction::LoadHtml { html, base_url }, INVALID_HANDLER)
        },
    )?;

    linker.func_wrap(
        "js",
        "webview_wait_for_load",
        |mut caller: Caller<'_, HostState>, id: i32| -> i32 {
            if !is_web_view(&caller, id) {
                return INVALID_HANDLER;
            }
            done(&mut caller, id, AidokuJsAction::WaitForLoad, INVALID_HANDLER)
        },
    )?;

    linker.func_wrap(
        "js",
        "webview_add_user_script",
        |mut caller: Caller<'_, HostState>,
         id: i32,
         ptr: i32,
         len: i32,
         at_document_end: i32,
         for_main_frame_only: i32|
         -> i32 {
            if !is_web_view(&caller, id) {
                return INVALID_HANDLER;
            }
            let Some(source) = text(&caller, ptr, len) else {
                return INVALID_STRING;
            };
            let action = AidokuJsAction::AddUserScript {
                source,
                at_document_end: at_document_end != 0,
                for_main_frame_only: for_main_frame_only != 0,
            };
            done(&mut caller, id, action, INVALID_HANDLER)
        },
    )?;

    linker.func_wrap(
        "js",
        "webview_get_cookies",
        |mut caller: Caller<'_, HostState>, id: i32| -> i32 {
            if !is_web_view(&caller, id) {
                return INVALID_HANDLER;
            }
            let Ok(answer) = ask(&mut caller, id, AidokuJsAction::GetCookies) else {
                return MISSING_RESULT;
            };
            let mut w = PostcardWriter::new();
            w.write_list(&answer.cookies, |w, cookie| {
                w.write_string(&cookie.name);
                w.write_string(&cookie.value);
                w.write_option(&cookie.expires, |w, at| w.write_i64(*at));
                w.write_string(&cookie.domain);
                w.write_string(&cookie.path);
                w.write_bool(cookie.secure);
                w.write_bool(cookie.http_only);
            });
            caller
                .data_mut()
                .store
                .store(StoredValue::Bytes(w.into_bytes()))
        },
    )?;

    linker.func_wrap(
        "js",
        "webview_delete_cookie",
        |mut caller: Caller<'_, HostState>,
         id: i32,
         name_ptr: i32,
         name_len: i32,
         value_ptr: i32,
         value_len: i32,
         domain_ptr: i32,
         domain_len: i32|
         -> i32 {
            if !is_web_view(&caller, id) {
                return INVALID_HANDLER;
            }
            let action = if name_len == -1 {
                AidokuJsAction::DeleteAllCookies
            } else if let Some(name) = text(&caller, name_ptr, name_len) {
                AidokuJsAction::DeleteCookie {
                    name,
                    value: text(&caller, value_ptr, value_len),
                    domain: text(&caller, domain_ptr, domain_len),
                }
            } else {
                return MISSING_COOKIE;
            };
            done(&mut caller, id, action, MISSING_COOKIE)
        },
    )?;

    Ok(())
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use wasmi::Val::I32;

    use super::*;
    use crate::aidoku_wasm::guest::Guest;
    use crate::aidoku_wasm::postcard::PostcardReader;

    #[test]
    fn a_web_view_is_told_all_a_source_says() {
        let heard = Arc::new(Mutex::new(Vec::new()));
        let told = heard.clone();
        let mut guest = Guest::with_js(move |request| {
            let answer = match &request.action {
                AidokuJsAction::EvaluateInPage(script) if script == "title" => AidokuJsResponse {
                    result: Some("One Piece".into()),
                    ..Default::default()
                },
                AidokuJsAction::GetCookies => AidokuJsResponse {
                    cookies: vec![AidokuCookie {
                        name: "a".into(),
                        value: "b".into(),
                        expires: Some(70),
                        domain: ".x.org".into(),
                        path: "/".into(),
                        secure: true,
                        http_only: false,
                    }],
                    ..Default::default()
                },
                AidokuJsAction::DeleteCookie { .. } => AidokuJsResponse {
                    error: Some(String::new()),
                    ..Default::default()
                },
                _ => AidokuJsResponse::default(),
            };
            told.lock().unwrap().push(request.action);
            answer
        });
        let view = guest.id("js.webview_create", &[]);
        let [at, length] = guest.put(b"let a");
        assert_eq!(guest.id("js.webview_add_user_script", &[I32(view), at, length, I32(0), I32(1)]), 0);
        let request = guest.id("net.init", &[I32(1)]);
        guest.with_texts("net.set_url", request, &["https://x.org/1"]);
        guest.with_texts("net.set_header", request, &["Cache-Control", "no-cache"]);
        guest.with_texts("net.set_body", request, &["q=1"]);
        assert_eq!(guest.id("js.webview_load", &[I32(view), I32(request)]), 0);
        assert_eq!(guest.id("js.webview_load", &[I32(view), I32(view)]), INVALID_REQUEST);

        let title = guest.with_texts("js.webview_eval", view, &["title"]);
        assert_eq!(guest.text(title), "One Piece");
        assert_eq!(guest.with_texts("js.webview_eval", view, &["nothing"]), MISSING_RESULT);
        assert_eq!(guest.with_texts("js.webview_eval", 99, &["title"]), INVALID_HANDLER);

        let cookies = guest.id("js.webview_get_cookies", &[I32(view)]);
        let cookies = guest.bytes(cookies);
        let mut r = PostcardReader::new(&cookies);
        assert_eq!(r.read_u8().unwrap(), 1);
        assert_eq!((r.read_string().unwrap(), r.read_string().unwrap()), ("a".into(), "b".into()));
        assert_eq!(r.read_option(|r| r.read_i64()).unwrap(), Some(70));
        assert_eq!(guest.with_texts("js.webview_delete_cookie", view, &["a", "b", "x.org"]), MISSING_COOKIE);
        guest.call("std.destroy", &[I32(view)]);

        let heard = heard.lock().unwrap();
        assert!(heard.iter().any(|action| matches!(action, AidokuJsAction::AddUserScript {
            source, at_document_end: false, for_main_frame_only: true,
        } if source == "let a")));
        assert!(heard.iter().any(|action| matches!(action, AidokuJsAction::Load(request)
            if request.method == "POST"
                && request.url == "https://x.org/1"
                && request.headers == [("Cache-Control".to_string(), "no-cache".to_string())]
                && request.body.as_deref() == Some(b"q=1"))));
        assert!(matches!(heard.last(), Some(AidokuJsAction::DestroyWebView)));
    }
}
