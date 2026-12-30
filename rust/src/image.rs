//! The pictures of a tree. The tree keeps a place for each, and `Stage` paints them over it, so that the next picture of
//! an animation does not draw the tree again.

use std::cell::RefCell;
use std::collections::HashMap;
use std::fs::OpenOptions;
use std::io::{Cursor, Read};
#[cfg(unix)]
use std::os::unix::fs::OpenOptionsExt;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::Path;
use std::rc::Rc;
use std::sync::{Arc, Weak};
use std::time::{Duration, Instant};

use gpui::{
    AppContext, Bounds, ContentMask, Context, Corners, Entity, Pixels, Render, RenderImage, SharedString, Size,
    StyleRefinement, SvgRenderer, Task, Window, canvas, div, point, prelude::*, px, size,
};
use image::codecs::{gif::GifDecoder, jpeg::JpegDecoder, png::PngDecoder, webp::WebPDecoder};
use image::metadata::Orientation;
use image::{AnimationDecoder, DynamicImage, Frame, ImageDecoder, ImageFormat, Limits};

use crate::canvas::Canvases;
use crate::link::{Link, Picture as Tree, Shapes};
use crate::svg;
use crate::tree::{Kind, Node};
use crate::view::View;

const LARGEST_FILE: u64 = 128 << 20;
/// All the pictures of an animation are in memory at once.
const LARGEST_DECODED: u64 = 256 << 20;
/// The side of the largest texture that every GPU takes.
const LONGEST_SIDE: u32 = 8192;
const MOST_FRAMES: usize = 2000;

struct Loaded {
    image: Arc<RenderImage>,
    size: Size<Pixels>,
    /// An SVG that is small enough to be an icon.
    svg: Option<Vec<u8>>,
}

#[derive(Clone)]
pub struct Picture {
    loaded: Arc<Loaded>,
    since: Instant,
}

impl Picture {
    pub fn size(&self) -> Size<Pixels> {
        self.loaded.size
    }

    /// The file itself, when it can be an icon.
    pub fn svg(&self) -> Option<&[u8]> {
        self.loaded.svg.as_deref()
    }

    /// The picture for now, and how long it stays.
    fn frame(&self) -> (usize, Option<Duration>) {
        let image = &self.loaded.image;
        let count = image.frame_count();
        if count < 2 {
            return (0, None);
        }
        // As browsers do with files that say that a picture takes almost no time.
        let delay = |frame| match Duration::from(image.delay(frame)) {
            delay if delay <= Duration::from_millis(10) => Duration::from_millis(100),
            delay => delay,
        };
        let whole: Duration = (0..count).map(delay).sum();
        let mut at = Duration::from_nanos((self.since.elapsed().as_nanos() % whole.as_nanos()) as u64);
        for frame in 0..count {
            if at < delay(frame) {
                return (frame, Some(delay(frame) - at));
            }
            at -= delay(frame);
        }
        (0, Some(delay(0)))
    }
}

pub enum Load {
    Waiting,
    Failed,
    Ready(Picture),
}

/// To drop one that loads ends its work, a file or a picture of an animation later.
enum Entry {
    Loading { _work: Task<()>, _wanted: Arc<()> },
    Failed,
    Ready(Arc<Loaded>),
}

struct Placed {
    picture: Picture,
    bounds: Bounds<Pixels>,
    mask: ContentMask<Pixels>,
}

#[derive(Default)]
struct State {
    files: HashMap<SharedString, Entry>,
    /// The pictures that left with the last change, for an app that goes back and forth between two.
    left: HashMap<SharedString, Entry>,
    /// What each place shows, also while its next file loads.
    places: HashMap<u64, Picture>,
    placed: Vec<Placed>,
}

#[derive(Clone, Default)]
pub struct Images(Rc<RefCell<State>>);

impl Images {
    /// Starts to load the files of the tree, which is drawn again when one is ready.
    pub fn load(&self, root: &Node, window: &mut Window, cx: &mut Context<View>) {
        let mut nodes = Vec::new();
        collect(root, &mut nodes);
        let mut state = self.0.borrow_mut();
        state.placed.clear();
        let mut gone = std::mem::take(&mut state.files);
        for file in nodes.iter().map(|node| &node.texts[0]) {
            if state.files.contains_key(file) {
                continue;
            }
            let known = gone.remove(file).or_else(|| state.left.remove(file));
            state.files.insert(file.clone(), known.unwrap_or_else(|| start(file.clone(), cx)));
        }
        gone.retain(|_, entry| matches!(entry, Entry::Ready(_)));
        if !gone.is_empty() {
            for entry in std::mem::replace(&mut state.left, gone).into_values() {
                if let Entry::Ready(loaded) = entry {
                    cx.drop_image(loaded.image.clone(), Some(window));
                }
            }
        }

        let mut last = std::mem::take(&mut state.places);
        for node in nodes {
            let shown = last.remove(&node.place);
            let picture = match &state.files[&node.texts[0]] {
                Entry::Failed => None,
                Entry::Loading { .. } => shown,
                Entry::Ready(loaded) => shown
                    .filter(|picture| Arc::ptr_eq(&picture.loaded, loaded))
                    .or_else(|| Some(Picture { loaded: loaded.clone(), since: Instant::now() })),
            };
            if let Some(picture) = picture {
                state.places.insert(node.place, picture);
            }
        }
    }

    pub fn get(&self, node: &Node) -> Load {
        let state = self.0.borrow();
        match state.places.get(&node.place) {
            Some(picture) => Load::Ready(picture.clone()),
            None if matches!(state.files.get(&node.texts[0]), Some(Entry::Failed)) => Load::Failed,
            None => Load::Waiting,
        }
    }

    fn finish(&self, file: SharedString, loaded: Option<Loaded>) {
        let entry = loaded.map_or(Entry::Failed, |loaded| Entry::Ready(Arc::new(loaded)));
        self.0.borrow_mut().files.insert(file, entry);
    }

    /// Gives how long the pictures that it paints stay.
    fn paint(&self, window: &mut Window) -> Option<Duration> {
        let mut next: Option<Duration> = None;
        for Placed { picture, bounds, mask } in &self.0.borrow().placed {
            if bounds.intersect(&mask.bounds).is_empty() {
                continue;
            }
            let (frame, stays) = picture.frame();
            next = next.into_iter().chain(stays).min();
            window.with_content_mask(Some(*mask), |window| {
                // It fails when the GPU has no memory left, and then its place stays empty.
                let image = picture.loaded.image.clone();
                let _ = window.paint_image(*bounds, *bounds, Corners::default(), image, frame, false);
            });
        }
        next
    }
}

fn start(file: SharedString, cx: &mut Context<View>) -> Entry {
    let (renderer, path, wanted) = (cx.svg_renderer(), file.clone(), Arc::new(()));
    let still_wanted = Arc::downgrade(&wanted);
    let work = cx.background_spawn(async move { decode(read(Path::new(path.as_ref()))?, &renderer, &still_wanted) });
    let work = cx.spawn(async move |view, cx| {
        let loaded = work.await;
        // The window is gone when this fails.
        let _ = view.update(cx, |view, cx| {
            view.images.finish(file, loaded);
            cx.notify();
        });
    });
    Entry::Loading { _work: work, _wanted: wanted }
}

fn read(path: &Path) -> Option<Vec<u8>> {
    // A pipe with no writer would hold the open for ever, and a device could give bytes for ever.
    let mut options = OpenOptions::new();
    options.read(true);
    #[cfg(unix)]
    options.custom_flags(libc::O_NONBLOCK);
    let file = options.open(path).ok()?;
    if !file.metadata().ok()?.is_file() {
        return None;
    }
    let mut bytes = Vec::new();
    file.take(LARGEST_FILE + 1).read_to_end(&mut bytes).ok()?;
    (bytes.len() as u64 <= LARGEST_FILE).then_some(bytes)
}

/// A decoder can panic on a file that is made for it, and that would end the thread.
fn decode(bytes: Vec<u8>, renderer: &SvgRenderer, wanted: &Weak<()>) -> Option<Loaded> {
    catch_unwind(AssertUnwindSafe(|| decoded(bytes, renderer, wanted))).ok().flatten()
}

fn decoded(bytes: Vec<u8>, renderer: &SvgRenderer, wanted: &Weak<()>) -> Option<Loaded> {
    wanted.upgrade()?;
    let data = Cursor::new(&bytes);
    let frames = match image::guess_format(&bytes) {
        Ok(ImageFormat::Gif) => animation(GifDecoder::new(data).ok()?, wanted)?,
        Ok(ImageFormat::WebP) => {
            let decoder = WebPDecoder::new(data).ok()?;
            // Its orientation is left out: the length that the file gives for it has no limit.
            if decoder.has_animation() { animation(decoder, wanted)? } else { vec![still(decoder, false)?] }
        }
        Ok(ImageFormat::Png) => vec![still(PngDecoder::with_limits(data, limits()).ok()?, true)?],
        Ok(ImageFormat::Jpeg) => vec![still(JpegDecoder::new(data).ok()?, true)?],
        Ok(_) => return None,
        Err(_) => {
            let size = svg::size_of(&bytes)?;
            let image = renderer.render_single_frame(&bytes, 1.0).ok()?;
            let svg = (bytes.len() <= svg::LARGEST_ICON).then_some(bytes);
            return Some(Loaded { image, size, svg });
        }
    };
    let image = Arc::new(RenderImage::new(frames));
    let size = image.size(0).map(|side| px(side.0 as f32));
    Some(Loaded { image, size, svg: None })
}

fn limits() -> Limits {
    let mut limits = Limits::default();
    limits.max_image_width = Some(LONGEST_SIDE);
    limits.max_image_height = Some(LONGEST_SIDE);
    limits.max_alloc = Some(LARGEST_DECODED);
    limits
}

fn still(mut decoder: impl ImageDecoder, turns: bool) -> Option<Frame> {
    fits(decoder.dimensions(), 1)?;
    // More than 4 bytes a pixel in some files.
    if decoder.total_bytes() > LARGEST_DECODED {
        return None;
    }
    decoder.set_limits(limits()).ok()?;
    let orientation = if turns { decoder.orientation().ok()? } else { Orientation::NoTransforms };
    let mut image = DynamicImage::from_decoder(decoder).ok()?;
    image.apply_orientation(orientation);
    Some(blue_first(Frame::new(image.into_rgba8())))
}

fn animation<'a>(mut decoder: impl ImageDecoder + AnimationDecoder<'a>, wanted: &Weak<()>) -> Option<Vec<Frame>> {
    let dimensions = decoder.dimensions();
    let mut frames = Vec::new();
    fits(dimensions, 1)?;
    // A picture of a GIF has a size of its own, and only these limits look at it.
    let mut limits = limits();
    (limits.max_image_width, limits.max_image_height) = (Some(dimensions.0), Some(dimensions.1));
    decoder.set_limits(limits).ok()?;
    // A file that is cut short moves as far as it goes.
    for frame in decoder.into_frames().map_while(Result::ok) {
        wanted.upgrade()?;
        frames.push(blue_first(frame));
        fits(dimensions, frames.len() as u64)?;
        if frames.len() > MOST_FRAMES {
            return None;
        }
    }
    (!frames.is_empty()).then_some(frames)
}

pub(crate) fn fits((width, height): (u32, u32), count: u64) -> Option<()> {
    let bytes = u64::from(width) * u64::from(height) * 4 * count;
    let sides = 1..=LONGEST_SIDE;
    (sides.contains(&width) && sides.contains(&height) && bytes <= LARGEST_DECODED).then_some(())
}

/// The order of the colors that GPUI takes.
fn blue_first(mut frame: Frame) -> Frame {
    frame.buffer_mut().as_chunks_mut::<4>().0.iter_mut().for_each(|pixel| pixel.swap(0, 2));
    frame
}

/// The room of a picture, which stands whole in the middle of it.
pub fn room(picture: Picture, images: Images) -> impl IntoElement {
    let paint = move |room: Bounds<Pixels>, _, window: &mut Window, _: &mut gpui::App| {
        let own = picture.size();
        let scale = (room.size.width / own.width).min(room.size.height / own.height).min(1.0);
        let shown = size(own.width * scale, own.height * scale);
        let start = room.center() - point(shown.width / 2.0, shown.height / 2.0);
        let placed = Placed { picture, bounds: Bounds::new(start, shown), mask: window.content_mask() };
        images.0.borrow_mut().placed.push(placed);
    };
    canvas(|_, _, _| (), paint).size_full()
}

fn collect<'a>(node: &'a Node, found: &mut Vec<&'a Node>) {
    if matches!(node.kind, Kind::Image | Kind::IconButton) {
        found.push(node);
    }
    node.children.iter().for_each(|child| collect(child, found));
}

pub struct Stage {
    view: Entity<View>,
    images: Images,
    canvases: Canvases,
    next: Option<Task<()>>,
}

impl Stage {
    pub fn new(link: Arc<Link>, cx: &mut Context<Self>) -> Self {
        let images = Images::default();
        let canvases = Canvases::default();
        let (shared, places) = (images.clone(), canvases.clone());
        Stage { view: cx.new(|_| View::new(link, shared, places)), images, canvases, next: None }
    }

    pub fn paint(&mut self, shapes: Shapes, cx: &mut Context<Self>) {
        self.canvases.show(shapes);
        cx.notify();
    }

    pub fn show(&mut self, tree: Tree, cx: &mut Context<Self>) {
        self.view.update(cx, |view, cx| {
            view.show(tree);
            cx.notify();
        });
    }
}

impl Render for Stage {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let (images, canvases, stage) = (self.images.clone(), self.canvases.clone(), cx.entity());
        let paint = move |_, _, window: &mut Window, cx: &mut gpui::App| {
            canvases.paint(window);
            let next = images.paint(window);
            stage.update(cx, |stage, cx| {
                stage.next = next.map(|wait| {
                    cx.spawn(async move |stage, cx| {
                        cx.background_executor().timer(wait).await;
                        // The window is gone when this fails.
                        let _ = stage.update(cx, |_, cx| cx.notify());
                    })
                });
            });
        };
        let tree = self.view.clone().cached(StyleRefinement::default().size_full());
        div().size_full().relative().child(tree).child(canvas(|_, _, _| (), paint).absolute().size_full())
    }
}

#[cfg(test)]
mod tests {
    use std::process::Command;
    use std::sync::mpsc::channel;

    use super::*;

    /// Fails when the work does not end.
    fn soon<T: Send + 'static>(work: impl FnOnce() -> T + Send + 'static) -> T {
        let (done, wait) = channel();
        std::thread::spawn(move || done.send(work()));
        wait.recv_timeout(Duration::from_secs(20)).expect("no end")
    }

    fn load(bytes: impl Into<Vec<u8>>) -> Option<Loaded> {
        let (bytes, wanted) = (bytes.into(), Arc::new(()));
        soon(move || decode(bytes, &SvgRenderer::new(Arc::new(())), &Arc::downgrade(&wanted)))
    }

    fn size_of(bytes: impl Into<Vec<u8>>) -> Option<(f32, f32)> {
        let loaded = load(bytes)?;
        Some((loaded.size.width.into(), loaded.size.height.into()))
    }

    /// A pipe that nobody writes to, and on Windows, which has none in a folder, an empty file.
    fn pipe(name: &str) -> String {
        let path = std::env::temp_dir().join(format!("{name}-{}", std::process::id()));
        if cfg!(unix) {
            assert!(Command::new("mkfifo").arg(&path).status().unwrap().success());
        } else {
            std::fs::write(&path, "").unwrap();
        }
        path.to_str().unwrap().to_string()
    }

    /// One picture on a screen of 10x10.
    fn gif(width: u16, height: u16) -> Vec<u8> {
        let mut bytes = b"GIF89a\x0a\0\x0a\0\x80\0\0\0\0\0\xff\0\0\x2c\0\0\0\0".to_vec();
        bytes.extend(width.to_le_bytes().into_iter().chain(height.to_le_bytes()));
        bytes.extend([0, 2]);
        // Codes of 3 bits: a clear and two pixels, over and over, and the end.
        let pairs = (usize::from(width) * usize::from(height)).div_ceil(2);
        let codes = (0..pairs).flat_map(|_| [4_u8, 0, 0]).chain([5]);
        let bits: Vec<u8> = codes.flat_map(|code| [code & 1, code >> 1 & 1, code >> 2]).collect();
        let data: Vec<u8> =
            bits.chunks(8).map(|bits| bits.iter().rev().fold(0, |byte, bit| byte << 1 | bit)).collect();
        for block in data.chunks(255) {
            bytes.push(block.len() as u8);
            bytes.extend(block);
        }
        bytes.extend([0, 0x3b]);
        bytes
    }

    #[test]
    fn shows_the_files_that_people_have() {
        let svg = r##"<?xml version="1.0"?>
            <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 34 18" width="34" height="18"><!-- no <image> -->
            <defs><linearGradient id="a"><stop stop-color="red"/><stop offset="1"/></linearGradient></defs>
            <g opacity=".5"><path fill="url(#a)" d="M0 0h34v18z"/></g></svg>"##;
        let files: [(&str, &[u8], usize); 6] = [
            ("JPEG", include_bytes!("../../test/fixtures/pictures/photo.jpg"), 1),
            ("PNG of 16 bits", include_bytes!("../../test/fixtures/pictures/deep.png"), 1),
            ("grey PNG", include_bytes!("../../test/fixtures/pictures/grey.png"), 1),
            ("WebP", include_bytes!("../../test/fixtures/pictures/still.webp"), 1),
            ("GIF with parts of a picture", include_bytes!("../../test/fixtures/pictures/partial.gif"), 5),
            ("SVG", svg.as_bytes(), 1),
        ];
        for (name, bytes, count) in files {
            let loaded = load(bytes).expect(name);
            assert_eq!((loaded.size, loaded.image.frame_count()), (size(px(34.0), px(18.0)), count), "{name}");
        }
    }

    #[cfg(unix)]
    #[test]
    fn a_pipe_is_no_picture() {
        let path = pipe("read");
        let file = path.clone();
        assert!(soon(move || read(Path::new(&file))).is_none());
        std::fs::remove_file(path).unwrap();
    }

    #[test]
    fn a_picture_of_a_gif_has_a_limit_of_its_own() {
        assert_eq!(size_of(gif(10, 10)), Some((10.0, 10.0)));
        assert_eq!(size_of(gif(11, 1)), None);
    }

    #[test]
    fn a_decoder_that_panics_gives_no_picture() {
        let vp8 = [
            0x70, 0x01, 0x00, 0x9d, 0x01, 0x2a, 0x10, 0x00, 0x10, 0x00, 0x09, 0x00, 0xac, 0x25, 0xa0, 0x02, 0x74,
            0x01, 0x40, 0x00, 0x00, 0xfe, 0xe2, 0xe0, 0xb5, 0xc5, 0xcd, 0x91, 0x14, 0x7f, 0xf0, 0x41, 0x7f, 0x43,
            0x9f, 0xd6, 0xde, 0x20, 0x00, 0x00,
        ];
        let chunk = |name: &[u8], data: &[u8]| [name, &(data.len() as u32).to_le_bytes(), data].concat();
        // It says 1x1, with one byte of alpha, and the picture in it is 16x16.
        let picture = [&[0; 16][..], &chunk(b"ALPH", &[0, 255]), &chunk(b"VP8 ", &vp8)].concat();
        let extended = chunk(b"VP8X", &[0x12, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
        let body = [b"WEBP", &extended[..], &chunk(b"ANIM", &[0; 6]), &chunk(b"ANMF", &picture)].concat();
        assert_eq!(size_of(chunk(b"RIFF", &body)), None);
    }

    #[test]
    fn draws_only_plain_shapes_of_an_svg() {
        let svg = |inside: &str| {
            let names = r#"xmlns="http://www.w3.org/2000/svg" xmlns:s="http://www.w3.org/2000/svg""#;
            size_of(format!(r#"<svg {names} width="40" height="20">{inside}</svg>"#))
        };
        let plain = r#"<defs><style>path{fill:red}</style></defs><g opacity=".5"><path d="M0 0h40v20z"/></g>"#;
        assert_eq!(svg(plain), Some((40.0, 20.0)));

        let path = pipe("svg");
        assert_eq!(svg(&format!(r#"<image href="{path}" width="9" height="9"/>"#)), None);
        assert_eq!(svg(&format!(r#"<s:image href="{path}" width="9" height="9"/>"#)), None);
        assert_eq!(svg(&format!(r#"<filter id="f"><feImage href="{path}"/></filter>"#)), None);
        std::fs::remove_file(path).unwrap();
        assert_eq!(svg(r##"<g id="a"><path d="M0 0h9v9z"/></g><use href="#a"/>"##), None);
        assert_eq!(svg(r#"<path style="filter:blur(9px)" d="M0 0h9v9z"/>"#), None);
        // Too many of these end the stack of a thread, and with it the program.
        let inner =
            |count| format!("{}{}", r#"<svg width="40" height="20" x="1">"#.repeat(count), "</svg>".repeat(count));
        assert_eq!(svg(&inner(90)), Some((40.0, 20.0)));
        assert_eq!(svg(&inner(1000)), None);
        let deep =
            |count| format!("{}{}", r#"<g opacity=".5"><path d="M0 0h9v9z"/>"#.repeat(count), "</g>".repeat(count));
        assert_eq!(svg(&deep(90)), Some((40.0, 20.0)));
        assert_eq!(svg(&deep(20_000)), None);
        assert_eq!(size_of(r#"<!DOCTYPE svg [<!ENTITY a "b">]><svg xmlns="http://www.w3.org/2000/svg"/>"#), None);
        assert_eq!(size_of([0x1f, 0x8b, 8, 0]), None);

        let square = |side: u32, inside: &str| {
            size_of(format!(
                r#"<svg xmlns="http://www.w3.org/2000/svg" width="{side}" height="{side}">{inside}</svg>"#
            ))
        };
        let beside = r#"<path opacity=".5" d="M0 0h900v900z"/><g opacity=".5"><path d="M0 0h9v9z"/></g>"#.repeat(30);
        assert_eq!(square(1000, &beside), Some((1000.0, 1000.0)));
        let nested = |depth| {
            let shape = r#"<path d="M0 0h4000v4000z"/>"#;
            format!("{}{shape}{shape}{}", r#"<g opacity=".5">"#.repeat(depth), "</g>".repeat(depth))
        };
        assert_eq!(square(4000, &nested(0)), Some((4000.0, 4000.0)));
        assert_eq!(square(4000, &nested(90)), None);
    }

    #[test]
    fn a_picture_has_two_sides_and_a_limit() {
        assert!(fits((8192, 8192), 1).is_some());
        assert!(fits((8193, 1), 1).is_none());
        assert!(fits((0, 9), 1).is_none());
        assert!(fits((4096, 4096), 5).is_none());
    }
}
