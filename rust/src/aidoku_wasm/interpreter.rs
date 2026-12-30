use flutter_rust_bridge::frb;
use wasmi::{
    Config, Engine, Func, Instance, Linker, Memory, Module, Store, StoreLimits, StoreLimitsBuilder,
    TrapCode, Val,
};

use super::host_defaults;
use super::host_net::{self, AidokuNetRequest, NetHandler};
use super::models::*;
use super::postcard::{PostcardReader, PostcardWriter};
use super::store::{GlobalStore, StoredValue};
use super::{host_canvas, host_env, host_html, host_js, host_std};

#[cfg(not(test))]
const CALL_FUEL: u64 = 10_000_000_000;
#[cfg(test)]
const CALL_FUEL: u64 = 1_000_000;

const MAX_MEMORY_BYTES: usize = 256 * 1024 * 1024;

const TIMED_OUT: &str = "extension timed out";

#[frb(opaque)]
pub(crate) struct HostState {
    limits: StoreLimits,
    pub store: GlobalStore,
    pub memory: Option<Memory>,
    pub source_key: String,
    pub handlers: Handlers,
    pub tokio_handle: tokio::runtime::Handle,
    pub last_error: Option<String>,
    pub last_print: Option<String>,
    pub rate_limit: Option<host_net::RateLimit>,
}

pub(crate) struct Handlers {
    pub net: NetHandler,
    pub js: host_js::JsHandler,
    pub draw: host_canvas::DrawHandler,
    pub print: Box<dyn Fn(String) + Send + Sync>,
    pub defaults: Box<dyn Fn(String) + Send + Sync>,
}

#[derive(Debug, Clone, Copy, Default)]
pub struct AidokuSourceFeatures {
    pub provides_listings: bool,
    pub dynamic_filters: bool,
    pub dynamic_listings: bool,
    pub provides_image_requests: bool,
    pub processes_pages: bool,
    pub processes_covers: bool,
}

#[frb(opaque)]
pub(crate) struct AidokuInterpreter {
    store: Store<HostState>,
    instance: Instance,
    memory: Memory,
    pub features: AidokuSourceFeatures,
}

pub(crate) type IResult<T> = Result<T, SourceError>;

impl AidokuInterpreter {
    pub fn create(
        bytes: &[u8],
        source_key: String,
        handlers: Handlers,
        tokio_handle: tokio::runtime::Handle,
    ) -> anyhow::Result<Self> {
        let mut config = Config::default();
        config.consume_fuel(true);
        let engine = Engine::new(&config);
        let module = Module::new(&engine, bytes)?;

        let host_state = HostState {
            limits: StoreLimitsBuilder::new()
                .memory_size(MAX_MEMORY_BYTES)
                .build(),
            store: GlobalStore::new(),
            memory: None,
            source_key,
            handlers,
            tokio_handle,
            last_error: None,
            last_print: None,
            rate_limit: None,
        };
        let mut store = Store::new(&engine, host_state);
        store.limiter(|state| &mut state.limits);
        store.set_fuel(CALL_FUEL)?;

        let mut linker: Linker<HostState> = Linker::new(&engine);
        host_std::link(&mut linker)?;
        host_net::link(&mut linker)?;
        host_html::link(&mut linker)?;
        host_defaults::link(&mut linker)?;
        host_env::link(&mut linker)?;
        host_canvas::link(&mut linker)?;
        host_js::link(&mut linker)?;

        let instance = linker.instantiate_and_start(&mut store, &module)?;

        let memory = instance
            .get_memory(&store, "memory")
            .ok_or_else(|| anyhow::anyhow!("WASM module does not export linear memory"))?;
        store.data_mut().memory = Some(memory);

        let has = |name: &str| instance.get_func(&store, name).is_some();
        let features = AidokuSourceFeatures {
            provides_listings: has("get_manga_list"),
            dynamic_filters: has("get_filters"),
            dynamic_listings: has("get_listings"),
            provides_image_requests: has("get_image_request"),
            processes_pages: has("process_page_image"),
            processes_covers: has("process_cover_image"),
        };

        let mut interpreter = Self {
            store,
            instance,
            memory,
            features,
        };
        interpreter.start()?;
        Ok(interpreter)
    }

    fn start(&mut self) -> anyhow::Result<()> {
        if let Some(func) = self.instance.get_func(&mut self.store, "start") {
            self.invoke(func, &[], &mut [])
                .map_err(|e| anyhow::anyhow!(e))?;
        }
        Ok(())
    }

    fn store_bytes(&mut self, bytes: Vec<u8>) -> i32 {
        self.store.data_mut().store.store(StoredValue::Bytes(bytes))
    }

    fn destroy(&mut self, desc: i32) {
        self.store.data_mut().store.take(desc);
    }

    fn store_context(&mut self, context: Option<&[(String, String)]>) -> i32 {
        let Some(context) = context else { return -1 };
        let mut w = PostcardWriter::new();
        w.write_map(context, |w, k| w.write_string(k), |w, v| w.write_string(v));
        self.store_bytes(w.into_bytes())
    }

    fn invoke(&mut self, func: Func, params: &[Val], results: &mut [Val]) -> Result<(), String> {
        self.store.set_fuel(CALL_FUEL).map_err(|e| e.to_string())?;
        func.call(&mut self.store, params, results).map_err(|e| {
            if e.as_trap_code() == Some(TrapCode::OutOfFuel) {
                TIMED_OUT.to_string()
            } else {
                e.to_string()
            }
        })
    }

    fn call_raw(&mut self, name: &str, args: &[i32]) -> IResult<i32> {
        let func = self
            .instance
            .get_func(&mut self.store, name)
            .ok_or(SourceError::Unimplemented)?;
        let params: Vec<Val> = args.iter().map(|a| Val::I32(*a)).collect();
        self.store.data_mut().last_error = None;
        let mut results = [Val::I32(0)];
        self.invoke(func, &params, &mut results)
            .map_err(SourceError::Message)?;
        match results[0] {
            Val::I32(v) => Ok(v),
            _ => Err(SourceError::Deserialize),
        }
    }

    fn handle_result(&mut self, result: i32) -> IResult<Vec<u8>> {
        if result < 0 {
            let cause = self.store.data_mut().last_error.take();
            return Err(SourceError::from_code(result, cause));
        }
        let pointer = result;
        let length = super::memory::read_u32(self.memory, &self.store, pointer)
            .map_err(|_| SourceError::Deserialize)?;
        if length == 0xFFFF_FFFF {
            let str_len = super::memory::read_u32(self.memory, &self.store, pointer.wrapping_add(8))
                .map_err(|_| SourceError::Deserialize)?
                .wrapping_sub(12);
            let msg = super::memory::read_string(self.memory, &self.store, pointer.wrapping_add(12), str_len as i32)
                .unwrap_or_default();
            self.free_result(pointer);
            return Err(SourceError::Message(msg));
        }
        let data = super::memory::read_bytes(self.memory, &self.store, pointer.wrapping_add(8), (length as i32).wrapping_sub(8))
            .map_err(|_| SourceError::Deserialize)?;
        self.free_result(pointer);
        Ok(data)
    }

    fn free_result(&mut self, pointer: i32) {
        if let Some(func) = self.instance.get_func(&mut self.store, "free_result") {
            let _ = self.invoke(func, &[Val::I32(pointer)], &mut []);
        }
    }

    pub fn get_manga_list(&mut self, listing: &Listing, page: i32) -> IResult<MangaPageResult> {
        let mut w = PostcardWriter::new();
        listing.to_postcard(&mut w);
        let listing_desc = self.store_bytes(w.into_bytes());
        let result = self.call_raw("get_manga_list", &[listing_desc, page]);
        self.destroy(listing_desc);
        let data = self.handle_result(result?)?;
        let mut r = PostcardReader::new(&data);
        MangaPageResult::from_postcard(&mut r).map_err(|_| SourceError::Deserialize)
    }

    pub fn get_search_manga_list(
        &mut self,
        query: Option<&str>,
        page: i32,
        filters: &[FilterValue],
    ) -> IResult<MangaPageResult> {
        let query_desc = self.store_bytes(query.unwrap_or("").as_bytes().to_vec());
        let mut fw = PostcardWriter::new();
        fw.write_list(filters, |w, f| f.to_postcard(w));
        let filters_desc = self.store_bytes(fw.into_bytes());
        let result = self.call_raw("get_search_manga_list", &[query_desc, page, filters_desc]);
        self.destroy(query_desc);
        self.destroy(filters_desc);
        let data = self.handle_result(result?)?;
        let mut r = PostcardReader::new(&data);
        MangaPageResult::from_postcard(&mut r).map_err(|_| SourceError::Deserialize)
    }

    pub fn get_manga_update(&mut self, manga: &Manga, needs_details: bool, needs_chapters: bool) -> IResult<Manga> {
        let mut w = PostcardWriter::new();
        manga.to_postcard(&mut w);
        let manga_desc = self.store_bytes(w.into_bytes());
        let result = self.call_raw(
            "get_manga_update",
            &[manga_desc, needs_details as i32, needs_chapters as i32],
        );
        self.destroy(manga_desc);
        let data = self.handle_result(result?)?;
        let mut r = PostcardReader::new(&data);
        Manga::from_postcard(&mut r).map_err(|_| SourceError::Deserialize)
    }

    pub fn get_page_list(&mut self, manga: &Manga, chapter: &Chapter) -> IResult<Vec<Page>> {
        let mut mw = PostcardWriter::new();
        manga.to_postcard(&mut mw);
        let manga_desc = self.store_bytes(mw.into_bytes());
        let mut cw = PostcardWriter::new();
        chapter.to_postcard(&mut cw);
        let chapter_desc = self.store_bytes(cw.into_bytes());
        let result = self.call_raw("get_page_list", &[manga_desc, chapter_desc]);
        self.destroy(manga_desc);
        self.destroy(chapter_desc);
        let data = self.handle_result(result?)?;
        let mut r = PostcardReader::new(&data);
        let store = &mut self.store.data_mut().store;
        r.read_list(|r| Page::from_postcard(r, store))
            .map_err(|_| SourceError::Deserialize)
    }

    pub fn get_filters(&mut self) -> IResult<Vec<Filter>> {
        let result = self.call_raw("get_filters", &[]);
        let data = self.handle_result(result?)?;
        let mut r = PostcardReader::new(&data);
        r.read_list(Filter::from_postcard).map_err(|_| SourceError::Deserialize)
    }

    pub fn get_listings(&mut self) -> IResult<Vec<Listing>> {
        let result = self.call_raw("get_listings", &[]);
        let data = self.handle_result(result?)?;
        let mut r = PostcardReader::new(&data);
        r.read_list(Listing::from_postcard).map_err(|_| SourceError::Deserialize)
    }

    pub fn get_image_request(
        &mut self,
        url: &str,
        context: Option<&[(String, String)]>,
    ) -> IResult<Option<AidokuNetRequest>> {
        let url_desc = self.store_bytes({
            let mut w = PostcardWriter::new();
            w.write_string(url);
            w.into_bytes()
        });
        let context_desc = self.store_context(context);
        let result = self.call_raw("get_image_request", &[url_desc, context_desc]);
        self.destroy(url_desc);
        self.destroy(context_desc);
        let data = self.handle_result(result?)?;
        let id = PostcardReader::new(&data)
            .read_i32()
            .map_err(|_| SourceError::Deserialize)?;
        Ok(match self.store.data_mut().store.take(id) {
            Some(StoredValue::NetRequest(request)) => request.data(),
            _ => None,
        })
    }

    pub fn process_page_image(
        &mut self,
        picture: AidokuPicture,
        context: Option<&[(String, String)]>,
    ) -> IResult<Vec<u8>> {
        let context = self.store_context(context);
        let done = self.rework("process_page_image", picture, &[context]);
        self.destroy(context);
        done
    }

    pub fn process_cover_image(&mut self, picture: AidokuPicture) -> IResult<Vec<u8>> {
        self.rework("process_cover_image", picture, &[])
    }

    fn rework(
        &mut self,
        export: &str,
        mut picture: AidokuPicture,
        with: &[i32],
    ) -> IResult<Vec<u8>> {
        let image = self.store_bytes(std::mem::take(&mut picture.file));
        let mut w = PostcardWriter::new();
        picture.to_postcard(&mut w, image);
        let response = self.store_bytes(w.into_bytes());
        let result = self.call_raw(export, &[&[response], with].concat());
        self.destroy(response);
        let done = result.and_then(|result| self.handle_result(result)).and_then(|data| {
            let id = PostcardReader::new(&data)
                .read_i32()
                .map_err(|_| SourceError::Deserialize)?;
            self.store
                .data_mut()
                .store
                .take_picture(id)
                .ok_or(SourceError::Canvas)
        });
        // Already taken if the source returned the picture unchanged
        self.destroy(image);
        done
    }

    pub fn dispose(&mut self) {
        self.store.data_mut().store.clear();
    }
}

#[cfg(test)]
impl AidokuInterpreter {
    pub fn write(&mut self, at: usize, bytes: &[u8]) {
        self.memory.write(&mut self.store, at, bytes).unwrap();
    }

    pub fn stored(&self, desc: i32) -> Option<&StoredValue> {
        self.store.data().store.get(desc)
    }

    pub fn call_import(&mut self, name: &str, with: &[Val]) -> Val {
        let func = self.instance.get_func(&self.store, name).unwrap();
        let mut gives: Vec<Val> = func
            .ty(&self.store)
            .results()
            .iter()
            .map(|t| Val::default_for_ty(*t))
            .collect();
        self.invoke(func, with, &mut gives).unwrap();
        gives.pop().unwrap_or(Val::I32(0))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::aidoku_wasm::guest::Guest;

    fn create(wasm: &[u8]) -> anyhow::Result<AidokuInterpreter> {
        let runtime = tokio::runtime::Runtime::new().unwrap();
        AidokuInterpreter::create(wasm, "t".into(), Guest::handlers(), runtime.handle().clone())
    }

    const SPIN: &[u8] = &[
        0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, // header
        0x01, 0x04, 0x01, 0x60, 0x00, 0x00, // type () -> ()
        0x03, 0x02, 0x01, 0x00, // one function
        0x05, 0x03, 0x01, 0x00, 0x01, // memory, 1 page
        0x07, 0x12, 0x02, 0x06, b'm', b'e', b'm', b'o', b'r', b'y', 0x02, 0x00, 0x05, b's', b't',
        b'a', b'r', b't', 0x00, 0x00, // exports
        0x0a, 0x09, 0x01, 0x07, 0x00, 0x03, 0x40, 0x0c, 0x00, 0x0b, 0x0b, // loop { br 0 }
    ];

    const HUGE_MEMORY: &[u8] = &[
        0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, // header
        0x05, 0x04, 0x01, 0x00, 0x88, 0x27, // memory, 5000 pages
        0x07, 0x0a, 0x01, 0x06, b'm', b'e', b'm', b'o', b'r', b'y', 0x02, 0x00, // export
    ];

    #[test]
    fn runaway_loop_is_stopped() {
        let err = create(SPIN).err().expect("a loop must not complete");
        assert!(err.to_string().contains(TIMED_OUT), "{err}");
    }

    #[test]
    fn memory_beyond_the_cap_is_refused() {
        assert!(create(HUGE_MEMORY).is_err());
    }
}
