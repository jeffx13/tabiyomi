use std::sync::Arc;

use flutter_rust_bridge::{frb, DartFnFuture};
use image::imageops;
use image::{ImageEncoder, Pixel, RgbaImage};
use wasmi::{Caller, Linker};

use super::host_net::AidokuNetRequest;
use super::memory;
use super::postcard::{PResult, PostcardReader};
use super::store::StoredValue;
use super::HostState;

const INVALID_CONTEXT: i32 = -1;
const INVALID_IMAGE_POINTER: i32 = -2;
const INVALID_IMAGE: i32 = -3;
const INVALID_SRC_RECT: i32 = -4;
const INVALID_RESULT: i32 = -5;
const INVALID_BOUNDS: i32 = -6;
const INVALID_PATH: i32 = -7;
const INVALID_STYLE: i32 = -8;
const INVALID_STRING: i32 = -9;
const INVALID_FONT: i32 = -10;
const FONT_LOAD_FAILED: i32 = -11;

/// Caps guest allocations, a huge one would abort the process
const MAX_PIXELS: u64 = 64_000_000;

fn within_limit(width: u64, height: u64) -> bool {
    width.saturating_mul(height) <= MAX_PIXELS
}

#[derive(Debug, Clone)]
pub struct AidokuDrawing {
    pub width: u32,
    pub height: u32,
    pub marks: Vec<AidokuMark>,
}

#[derive(Debug, Clone)]
pub struct AidokuMark {
    pub transform: Vec<f64>,
    pub color: u32,
    pub shape: AidokuShape,
}

#[derive(Debug, Clone)]
pub enum AidokuShape {
    Fill {
        path: Vec<AidokuPathStep>,
    },
    Stroke {
        path: Vec<AidokuPathStep>,
        width: f64,
        cap: u8,
        join: u8,
        miter_limit: f64,
        dashes: Vec<f64>,
        dash_offset: f64,
    },
    Text {
        text: String,
        size: f64,
        x: f64,
        y: f64,
        font: AidokuFont,
    },
}

#[derive(Debug, Clone)]
pub enum AidokuPathStep {
    MoveTo(f64, f64),
    LineTo(f64, f64),
    QuadTo(f64, f64, f64, f64),
    CubicTo(f64, f64, f64, f64, f64, f64),
    Arc(f64, f64, f64, f64, f64),
    Close,
}

#[derive(Debug, Clone, Default)]
pub struct AidokuFont {
    pub family: Option<String>,
    pub weight: u32,
    pub file: Option<Vec<u8>>,
}

pub(crate) type DrawHandler =
    Arc<dyn Fn(AidokuDrawing) -> DartFnFuture<Vec<u8>> + Send + Sync + 'static>;

#[frb(opaque)]
pub(crate) struct Picture {
    pixels: RgbaImage,
    file: Option<Vec<u8>>,
}

impl Picture {
    fn read(file: &[u8]) -> Option<Self> {
        let reader = image::ImageReader::new(std::io::Cursor::new(file))
            .with_guessed_format()
            .ok()?;
        let (w, h) = reader.into_dimensions().ok()?;
        if !within_limit(w as u64, h as u64) {
            return None;
        }
        Some(Self {
            pixels: image::load_from_memory(file).ok()?.to_rgba8(),
            file: Some(file.to_vec()),
        })
    }

    pub fn into_file(self) -> Option<Vec<u8>> {
        self.file.or_else(|| encode_png(&self.pixels))
    }

    fn file(&self) -> Option<Vec<u8>> {
        self.file.clone().or_else(|| encode_png(&self.pixels))
    }
}

#[derive(Clone, Copy)]
struct Rect {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
}

#[derive(Clone, Copy)]
struct Transform {
    a: f32,
    b: f32,
    c: f32,
    d: f32,
    e: f32,
    f: f32,
}

impl Transform {
    const NONE: Self = Self { a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 0.0, f: 0.0 };

    fn apply(&self, x: f32, y: f32) -> (f32, f32) {
        (self.a * x + self.c * y + self.e, self.b * x + self.d * y + self.f)
    }

    fn inverse(&self) -> Option<Self> {
        let area = self.a * self.d - self.b * self.c;
        if !area.is_normal() {
            return None;
        }
        let (a, b) = (self.d / area, -self.b / area);
        let (c, d) = (-self.c / area, self.a / area);
        Some(Self {
            a,
            b,
            c,
            d,
            e: -(a * self.e + c * self.f),
            f: -(b * self.e + d * self.f),
        })
    }
}

#[frb(opaque)]
pub(crate) struct Canvas {
    pixels: RgbaImage,
    transform: Transform,
    marks: Vec<AidokuMark>,
}

impl Canvas {
    fn draw(&mut self, picture: &RgbaImage, from: Rect, to: Rect) {
        let Some(back) = self.transform.inverse() else { return };
        let (across, down) = (from.width / to.width, from.height / to.height);
        if !across.is_finite() || !down.is_finite() {
            return;
        }
        let corners = [
            self.transform.apply(to.x, to.y),
            self.transform.apply(to.x + to.width, to.y),
            self.transform.apply(to.x, to.y + to.height),
            self.transform.apply(to.x + to.width, to.y + to.height),
        ];
        let span = |of: fn(&(f32, f32)) -> f32, limit: u32| {
            let low = corners.iter().map(of).fold(f32::MAX, f32::min);
            let high = corners.iter().map(of).fold(f32::MIN, f32::max);
            (low.floor() as u32)..(high.ceil() as u32).min(limit)
        };
        let (width, height) = picture.dimensions();
        let turned = self.transform.a.hypot(self.transform.b);
        let as_it_is = (across / turned - 1.0).abs() < 1e-3 && (down / turned - 1.0).abs() < 1e-3;
        let columns = span(|corner| corner.0, self.pixels.width());
        for y in span(|corner| corner.1, self.pixels.height()) {
            for x in columns.clone() {
                let (u, v) = back.apply(x as f32 + 0.5, y as f32 + 0.5);
                let (u, v) = (u - to.x, v - to.y);
                if u < 0.0 || v < 0.0 || u >= to.width || v >= to.height {
                    continue;
                }
                let (u, v) = (from.x + u * across, from.y + v * down);
                if u < 0.0 || v < 0.0 || u >= width as f32 || v >= height as f32 {
                    continue;
                }
                let color = if as_it_is {
                    *picture.get_pixel(u as u32, v as u32)
                } else {
                    let within = |at: f32, end: u32| (at - 0.5).clamp(0.0, end as f32 - 1.0);
                    match imageops::interpolate_bilinear(picture, within(u, width), within(v, height)) {
                        Some(color) => color,
                        None => continue,
                    }
                };
                let under = self.pixels.get_pixel_mut(x, y);
                if color[3] == u8::MAX {
                    *under = color;
                } else {
                    under.blend(&color);
                }
            }
        }
    }
}

fn mark(transform: Transform, [r, g, b, a]: [f32; 4], shape: AidokuShape) -> AidokuMark {
    let part = |value: f32| (value.clamp(0.0, 1.0) * 255.0).round() as u8;
    AidokuMark {
        transform: [transform.a, transform.b, transform.c, transform.d, transform.e, transform.f]
            .map(f64::from)
            .to_vec(),
        color: u32::from_be_bytes([part(a), part(r), part(g), part(b)]),
        shape,
    }
}

fn read_path(data: &[u8]) -> PResult<Vec<AidokuPathStep>> {
    fn number(r: &mut PostcardReader) -> PResult<f64> {
        r.read_f32().map(f64::from)
    }
    PostcardReader::new(data).read_list(|r| {
        let n = number;
        Ok(match r.read_u8()? {
            0 => AidokuPathStep::MoveTo(n(r)?, n(r)?),
            1 => AidokuPathStep::LineTo(n(r)?, n(r)?),
            2 => AidokuPathStep::QuadTo(n(r)?, n(r)?, n(r)?, n(r)?),
            3 => AidokuPathStep::CubicTo(n(r)?, n(r)?, n(r)?, n(r)?, n(r)?, n(r)?),
            4 => AidokuPathStep::Arc(n(r)?, n(r)?, n(r)?, n(r)?, n(r)?),
            _ => AidokuPathStep::Close,
        })
    })
}

fn read_stroke(data: &[u8], path: Vec<AidokuPathStep>) -> PResult<([f32; 4], AidokuShape)> {
    let mut r = PostcardReader::new(data);
    let color = [r.read_f32()?, r.read_f32()?, r.read_f32()?, r.read_f32()?];
    let shape = AidokuShape::Stroke {
        path,
        width: r.read_f32()?.into(),
        cap: r.read_u8()?,
        join: r.read_u8()?,
        miter_limit: r.read_f32()?.into(),
        dashes: r.read_list(|r| r.read_f32().map(f64::from))?,
        dash_offset: r.read_f32()?.into(),
    };
    Ok((color, shape))
}

fn laid_down(caller: &Caller<'_, HostState>, pointer: i32) -> Option<Vec<u8>> {
    let mem = caller.data().memory?;
    let length = memory::read_u32(mem, caller, pointer).ok()?;
    memory::read_bytes(mem, caller, pointer.checked_add(8)?, length.checked_sub(8)? as i32).ok()
}

fn text_at(caller: &Caller<'_, HostState>, pointer: i32, length: i32) -> Option<String> {
    memory::read_string(caller.data().memory?, caller, pointer, length).ok()
}

pub(crate) fn link(linker: &mut Linker<HostState>) -> anyhow::Result<()> {
    linker.func_wrap(
        "canvas",
        "new_context",
        |mut caller: Caller<'_, HostState>, width: f32, height: f32| -> i32 {
            if width <= 0.0 || height <= 0.0 || !within_limit(width as u64, height as u64) {
                return INVALID_BOUNDS;
            }
            caller.data_mut().store.store(StoredValue::Canvas(Canvas {
                pixels: RgbaImage::new(width as u32, height as u32),
                transform: Transform::NONE,
                marks: Vec::new(),
            }))
        },
    )?;

    linker.func_wrap(
        "canvas",
        "set_transform",
        |mut caller: Caller<'_, HostState>,
         canvas: i32,
         translate_x: f32,
         translate_y: f32,
         scale_x: f32,
         scale_y: f32,
         angle: f32|
         -> i32 {
            let Some(canvas) = caller.data_mut().store.canvas(canvas) else {
                return INVALID_CONTEXT;
            };
            let (sin, cos) = angle.sin_cos();
            canvas.transform = Transform {
                a: scale_x * cos,
                b: scale_y * sin,
                c: -scale_x * sin,
                d: scale_y * cos,
                e: translate_x,
                f: translate_y,
            };
            0
        },
    )?;

    linker.func_wrap(
        "canvas",
        "draw_image",
        |mut caller: Caller<'_, HostState>,
         canvas: i32,
         picture: i32,
         x: f32,
         y: f32,
         width: f32,
         height: f32|
         -> i32 {
            draw(&mut caller, canvas, picture, None, Rect { x, y, width, height })
        },
    )?;

    linker.func_wrap(
        "canvas",
        "copy_image",
        |mut caller: Caller<'_, HostState>,
         canvas: i32,
         picture: i32,
         src_x: f32,
         src_y: f32,
         src_width: f32,
         src_height: f32,
         x: f32,
         y: f32,
         width: f32,
         height: f32|
         -> i32 {
            let from = Rect { x: src_x, y: src_y, width: src_width, height: src_height };
            draw(&mut caller, canvas, picture, Some(from), Rect { x, y, width, height })
        },
    )?;

    linker.func_wrap(
        "canvas",
        "fill",
        |mut caller: Caller<'_, HostState>,
         canvas: i32,
         path: i32,
         r: f32,
         g: f32,
         b: f32,
         a: f32|
         -> i32 {
            let path = laid_down(&caller, path).and_then(|data| read_path(&data).ok());
            let Some(canvas) = caller.data_mut().store.canvas(canvas) else {
                return INVALID_CONTEXT;
            };
            let Some(path) = path else { return INVALID_PATH };
            let shape = AidokuShape::Fill { path };
            canvas.marks.push(mark(canvas.transform, [r, g, b, a], shape));
            0
        },
    )?;

    linker.func_wrap(
        "canvas",
        "stroke",
        |mut caller: Caller<'_, HostState>, canvas: i32, path: i32, style: i32| -> i32 {
            let path = laid_down(&caller, path).and_then(|data| read_path(&data).ok());
            let style = laid_down(&caller, style);
            let Some(canvas) = caller.data_mut().store.canvas(canvas) else {
                return INVALID_CONTEXT;
            };
            let Some(path) = path else { return INVALID_PATH };
            let Some((color, shape)) = style.and_then(|data| read_stroke(&data, path).ok()) else {
                return INVALID_STYLE;
            };
            canvas.marks.push(mark(canvas.transform, color, shape));
            0
        },
    )?;

    linker.func_wrap(
        "canvas",
        "draw_text",
        |mut caller: Caller<'_, HostState>,
         canvas: i32,
         text_ptr: i32,
         text_len: i32,
         size: f32,
         x: f32,
         y: f32,
         font: i32,
         r: f32,
         g: f32,
         b: f32,
         a: f32|
         -> i32 {
            let text = text_at(&caller, text_ptr, text_len);
            let font = match caller.data().store.get(font) {
                Some(StoredValue::Font(font)) => Some(font.clone()),
                _ => None,
            };
            let Some(canvas) = caller.data_mut().store.canvas(canvas) else {
                return INVALID_CONTEXT;
            };
            let Some(font) = font else { return INVALID_FONT };
            let Some(text) = text else { return INVALID_STRING };
            let shape = AidokuShape::Text {
                text,
                size: size.into(),
                x: x.into(),
                y: y.into(),
                font,
            };
            canvas.marks.push(mark(canvas.transform, [r, g, b, a], shape));
            0
        },
    )?;

    linker.func_wrap(
        "canvas",
        "new_font",
        |mut caller: Caller<'_, HostState>, name_ptr: i32, name_len: i32| -> i32 {
            let Some(family) = text_at(&caller, name_ptr, name_len) else {
                return INVALID_STRING;
            };
            caller.data_mut().store.store(StoredValue::Font(AidokuFont {
                family: Some(family),
                weight: 400,
                file: None,
            }))
        },
    )?;

    linker.func_wrap(
        "canvas",
        "system_font",
        |mut caller: Caller<'_, HostState>, weight: i32| -> i32 {
            caller.data_mut().store.store(StoredValue::Font(AidokuFont {
                weight: (weight.clamp(0, 8) as u32 + 1) * 100,
                ..Default::default()
            }))
        },
    )?;

    linker.func_wrap(
        "canvas",
        "load_font",
        |mut caller: Caller<'_, HostState>, url_ptr: i32, url_len: i32| -> i32 {
            let Some(url) = text_at(&caller, url_ptr, url_len) else {
                return INVALID_STRING;
            };
            let request = AidokuNetRequest {
                method: "GET".into(),
                url: url.clone(),
                headers: Vec::new(),
                body: None,
                timeout_ms: 60_000,
            };
            let state = caller.data();
            let answer = state.tokio_handle.block_on((state.handlers.net)(request));
            if answer.status_code != 200 || answer.body.is_empty() {
                return FONT_LOAD_FAILED;
            }
            caller.data_mut().store.store(StoredValue::Font(AidokuFont {
                family: Some(url),
                weight: 400,
                file: Some(answer.body),
            }))
        },
    )?;

    linker.func_wrap(
        "canvas",
        "get_image",
        |mut caller: Caller<'_, HostState>, canvas: i32| -> i32 {
            if !matches!(caller.data().store.get(canvas), Some(StoredValue::Canvas(_))) {
                return INVALID_CONTEXT;
            }
            if !draw_marks(&mut caller, canvas) {
                return INVALID_RESULT;
            }
            let Some(canvas) = caller.data_mut().store.canvas(canvas) else {
                return INVALID_CONTEXT;
            };
            let pixels = canvas.pixels.clone();
            let picture = Picture { pixels, file: None };
            caller.data_mut().store.store(StoredValue::Image(picture))
        },
    )?;

    linker.func_wrap(
        "canvas",
        "new_image",
        |mut caller: Caller<'_, HostState>, data_ptr: i32, data_len: i32| -> i32 {
            let mem = caller.data().memory.unwrap();
            let Ok(file) = memory::read_bytes(mem, &caller, data_ptr, data_len) else {
                return INVALID_IMAGE;
            };
            match Picture::read(&file) {
                Some(picture) => caller.data_mut().store.store(StoredValue::Image(picture)),
                None => INVALID_IMAGE,
            }
        },
    )?;

    linker.func_wrap(
        "canvas",
        "get_image_data",
        |mut caller: Caller<'_, HostState>, picture: i32| -> i32 {
            let file = match caller.data().store.get(picture) {
                Some(StoredValue::Image(picture)) => picture.file(),
                Some(StoredValue::Bytes(file)) => Some(file.clone()),
                _ => return INVALID_IMAGE_POINTER,
            };
            match file {
                Some(file) => caller.data_mut().store.store(StoredValue::Bytes(file)),
                None => INVALID_IMAGE,
            }
        },
    )?;

    linker.func_wrap(
        "canvas",
        "get_image_width",
        |mut caller: Caller<'_, HostState>, picture: i32| -> f32 {
            match picture_of(&mut caller, picture) {
                Some(picture) => picture.pixels.width() as f32,
                None => INVALID_IMAGE_POINTER as f32,
            }
        },
    )?;

    linker.func_wrap(
        "canvas",
        "get_image_height",
        |mut caller: Caller<'_, HostState>, picture: i32| -> f32 {
            match picture_of(&mut caller, picture) {
                Some(picture) => picture.pixels.height() as f32,
                None => INVALID_IMAGE_POINTER as f32,
            }
        },
    )?;

    Ok(())
}

fn encode_png(img: &RgbaImage) -> Option<Vec<u8>> {
    let mut out = Vec::new();
    image::codecs::png::PngEncoder::new(&mut out)
        .write_image(
            img,
            img.width(),
            img.height(),
            image::ExtendedColorType::Rgba8,
        )
        .ok()?;
    Some(out)
}

fn picture_of<'a>(caller: &'a mut Caller<'_, HostState>, id: i32) -> Option<&'a Picture> {
    let store = &mut caller.data_mut().store;
    if let Some(StoredValue::Bytes(file)) = store.get(id) {
        let picture = Picture::read(file)?;
        store.set(id, StoredValue::Image(picture));
    }
    match store.get(id) {
        Some(StoredValue::Image(picture)) => Some(picture),
        _ => None,
    }
}

fn draw(
    caller: &mut Caller<'_, HostState>,
    canvas_id: i32,
    picture_id: i32,
    from: Option<Rect>,
    to: Rect,
) -> i32 {
    let Some(picture) = picture_of(caller, picture_id) else {
        return INVALID_IMAGE_POINTER;
    };
    let (width, height) = (picture.pixels.width() as f32, picture.pixels.height() as f32);
    let from = from.unwrap_or(Rect { x: 0.0, y: 0.0, width, height });
    if from.x >= width || from.y >= height || from.x + from.width <= 0.0 || from.y + from.height <= 0.0 {
        return INVALID_SRC_RECT;
    }
    if !draw_marks(caller, canvas_id) {
        return INVALID_RESULT;
    }
    let Some(StoredValue::Canvas(mut canvas)) = caller.data_mut().store.take(canvas_id) else {
        return INVALID_CONTEXT;
    };
    if let Some(picture) = picture_of(caller, picture_id) {
        canvas.draw(&picture.pixels, from, to);
    }
    caller.data_mut().store.set(canvas_id, StoredValue::Canvas(canvas));
    0
}

fn draw_marks(caller: &mut Caller<'_, HostState>, canvas_id: i32) -> bool {
    let Some(canvas) = caller.data_mut().store.canvas(canvas_id) else {
        return true;
    };
    if canvas.marks.is_empty() {
        return true;
    }
    let (width, height) = canvas.pixels.dimensions();
    let marks = std::mem::take(&mut canvas.marks);
    let state = caller.data();
    let drawing = AidokuDrawing { width, height, marks };
    let drawn = state.tokio_handle.block_on((state.handlers.draw)(drawing));
    let Some(over) = RgbaImage::from_raw(width, height, drawn) else {
        return false;
    };
    if let Some(canvas) = caller.data_mut().store.canvas(canvas_id) {
        imageops::overlay(&mut canvas.pixels, &over, 0, 0);
    }
    true
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use image::Rgba;
    use wasmi::Val::{self, F32, I32};

    use super::*;
    use crate::aidoku_wasm::guest::Guest;
    use crate::aidoku_wasm::interpreter::Handlers;
    use crate::aidoku_wasm::postcard::PostcardWriter;

    fn f(value: f32) -> Val {
        F32(value.into())
    }

    fn picture(width: u32, height: u32) -> Vec<u8> {
        let pixels = RgbaImage::from_fn(width, height, |x, y| Rgba([x as u8, y as u8, 9, 255]));
        encode_png(&pixels).unwrap()
    }

    fn drawn(guest: &mut Guest, canvas: i32) -> RgbaImage {
        let id = guest.id("canvas.get_image", &[I32(canvas)]);
        let file = guest.id("canvas.get_image_data", &[I32(id)]);
        image::load_from_memory(&guest.bytes(file)).unwrap().to_rgba8()
    }

    #[test]
    fn tiles_of_a_broken_width_meet() {
        let mut guest = Guest::new();
        let file = guest.put(&picture(100, 30));
        let source = guest.id("canvas.new_image", &file);
        let canvas = guest.id("canvas.new_context", &[f(100.0), f(30.0)]);
        let column = 100.0 / 7.0;
        for i in 0..7 {
            let (from, to) = ((6 - i) as f32 * column, i as f32 * column);
            let numbers = [from, 0.0, column, 30.0, to, 0.0, column, 30.0].map(f);
            let with = [vec![I32(canvas), I32(source)], numbers.to_vec()].concat();
            assert_eq!(guest.id("canvas.copy_image", &with), 0);
        }
        let done = drawn(&mut guest, canvas);
        assert!(done.pixels().all(|pixel| pixel[3] == 255), "a gap between two tiles");
        assert_eq!(done.get_pixel(0, 3)[1], 3);
        assert_eq!(done.get_pixel(3, 0)[0], 89);
        assert_eq!(done.get_pixel(50, 0)[0], 50);
        assert_eq!(done.get_pixel(97, 0)[0], 11);
    }

    #[test]
    fn a_turned_tile_lands_where_it_was_cut() {
        let mut guest = Guest::new();
        let file = guest.put(&picture(4, 4));
        let source = guest.id("canvas.new_image", &file);
        let canvas = guest.id("canvas.new_context", &[f(4.0), f(4.0)]);
        let quarter = std::f32::consts::FRAC_PI_2;
        let turn = [0.0, 0.0, 1.0, 1.0, quarter].map(f);
        guest.id("canvas.set_transform", &[vec![I32(canvas)], turn.to_vec()].concat());
        let to = [0.0, -4.0, 4.0, 4.0].map(f);
        guest.id("canvas.draw_image", &[vec![I32(canvas), I32(source)], to.to_vec()].concat());
        let done = drawn(&mut guest, canvas);
        assert_eq!(done.get_pixel(3, 0).0, [0, 0, 9, 255]);
        assert_eq!(done.get_pixel(3, 3).0, [3, 0, 9, 255]);
        assert_eq!(done.get_pixel(0, 0).0, [0, 3, 9, 255]);
    }

    #[test]
    fn a_picture_only_looked_at_keeps_its_file() {
        let mut guest = Guest::new();
        let file = picture(5, 7);
        let at = guest.put(&file);
        let id = guest.id("canvas.new_image", &at);
        assert_eq!(guest.number("canvas.get_image_width", id), 5.0);
        assert_eq!(guest.number("canvas.get_image_height", id), 7.0);
        let data = guest.id("canvas.get_image_data", &[I32(id)]);
        assert_eq!(guest.bytes(data), file);
        assert!(guest.number("canvas.get_image_width", 99) < 0.0);
    }

    #[test]
    fn the_app_draws_shapes_and_text() {
        let asked = Arc::new(Mutex::new(Vec::new()));
        let heard = asked.clone();
        let mut guest = Guest::with(Handlers {
            draw: Arc::new(move |drawing: AidokuDrawing| {
                let pixel: [u8; 4] = [1, 2, 3, 255];
                let pixels = pixel.repeat((drawing.width * drawing.height) as usize);
                heard.lock().unwrap().push(drawing);
                Box::pin(async move { pixels })
            }),
            ..Guest::handlers()
        });
        let canvas = guest.id("canvas.new_context", &[f(2.0), f(2.0)]);
        let mut path = PostcardWriter::new();
        path.write_u8(3);
        for (kind, numbers) in [(0, vec![1.0, 2.0]), (4, vec![3.0, 4.0, 5.0, 0.0, 1.5]), (5, vec![])] {
            path.write_u8(kind);
            numbers.into_iter().for_each(|n| path.write_f32(n));
        }
        let path = guest.lay_down(path.into_bytes());
        let white = [1.0, 1.0, 1.0, 0.5].map(f);
        assert_eq!(guest.id("canvas.fill", &[vec![I32(canvas), path.clone()], white.to_vec()].concat()), 0);
        let mut style = PostcardWriter::new();
        [0.0, 0.0, 1.0, 1.0, 2.5].into_iter().for_each(|n| style.write_f32(n));
        style.write_u8(2);
        style.write_u8(1);
        style.write_f32(10.0);
        style.write_list(&[4.0, 2.0], |w, n| w.write_f32(*n));
        style.write_f32(1.0);
        let style = guest.lay_down(style.into_bytes());
        assert_eq!(guest.id("canvas.stroke", &[I32(canvas), path, style]), 0);
        let bold = guest.id("canvas.system_font", &[I32(6)]);
        let [text, length] = guest.put("吐槽".as_bytes());
        let place = [12.0, 1.0, 2.0].map(f);
        let with = [vec![I32(canvas), text, length], place.to_vec(), vec![I32(bold)], white.to_vec()].concat();
        assert_eq!(guest.id("canvas.draw_text", &with), 0);

        assert_eq!(drawn(&mut guest, canvas).get_pixel(1, 1).0, [1, 2, 3, 255]);
        let asked = asked.lock().unwrap();
        let [drawing] = asked.as_slice() else { panic!("asked {} times", asked.len()) };
        assert_eq!(drawing.marks[0].color, 0x80ffffff);
        assert!(matches!(&drawing.marks[0].shape, AidokuShape::Fill { path }
            if matches!(path[1], AidokuPathStep::Arc(x, _, radius, _, sweep) if x == 3.0 && radius == 5.0 && sweep == 1.5)));
        assert_eq!(drawing.marks[1].color, 0xff0000ff);
        assert!(matches!(&drawing.marks[1].shape, AidokuShape::Stroke { width, cap: 2, join: 1, dashes, .. }
            if *width == 2.5 && dashes == &[4.0, 2.0]));
        assert!(matches!(&drawing.marks[2].shape, AidokuShape::Text { text, font, .. }
            if text == "吐槽" && font.weight == 700));
    }
}
