use std::collections::HashMap;
use std::sync::Arc;

use flutter_rust_bridge::frb;
use parking_lot::Mutex;
use scraper::Html;

use super::host_canvas::{AidokuFont, Canvas, Picture};
use super::host_net::NetRequestState;

#[frb(opaque)]
pub(crate) struct HtmlDoc {
    pub html: Mutex<Html>,
    pub base_url: Option<String>,
}

#[frb(opaque)]
#[derive(Clone)]
pub(crate) struct HtmlNode {
    pub doc: Arc<HtmlDoc>,
    pub id: ego_tree::NodeId,
}

pub(crate) enum StoredValue {
    Bytes(Vec<u8>),
    NetRequest(NetRequestState),
    HtmlDocRoot(Arc<HtmlDoc>),
    HtmlNode(HtmlNode),
    HtmlNodeList(Vec<HtmlNode>),
    Canvas(Canvas),
    Image(Picture),
    Font(AidokuFont),
    JsContext,
    WebView,
}

#[frb(opaque)]
#[derive(Default)]
pub(crate) struct GlobalStore {
    storage: HashMap<i32, StoredValue>,
    next: i32,
}

impl GlobalStore {
    pub fn new() -> Self {
        Self {
            storage: HashMap::new(),
            next: 1,
        }
    }

    pub fn store(&mut self, value: StoredValue) -> i32 {
        let desc = self.next;
        self.storage.insert(desc, value);
        self.next += 1;
        desc
    }

    pub fn get(&self, desc: i32) -> Option<&StoredValue> {
        self.storage.get(&desc)
    }

    pub fn get_mut(&mut self, desc: i32) -> Option<&mut StoredValue> {
        self.storage.get_mut(&desc)
    }

    pub fn set(&mut self, desc: i32, value: StoredValue) {
        self.storage.insert(desc, value);
    }

    pub fn canvas(&mut self, desc: i32) -> Option<&mut Canvas> {
        match self.storage.get_mut(&desc)? {
            StoredValue::Canvas(canvas) => Some(canvas),
            _ => None,
        }
    }

    pub fn take(&mut self, desc: i32) -> Option<StoredValue> {
        self.storage.remove(&desc)
    }

    pub fn take_picture(&mut self, desc: i32) -> Option<Vec<u8>> {
        match self.take(desc)? {
            StoredValue::Image(picture) => picture.into_file(),
            StoredValue::Bytes(file) => Some(file),
            _ => None,
        }
    }

    pub fn clear(&mut self) {
        self.storage.clear();
        self.next = 1;
    }

    pub fn as_bytes(&self, desc: i32) -> Option<Vec<u8>> {
        match self.storage.get(&desc)? {
            StoredValue::Bytes(bytes) => Some(bytes.clone()),
            _ => None,
        }
    }
}
