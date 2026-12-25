//! The pictures of a tree. The tree keeps a place for each, and `Stage` paints them over it, so that the next picture of
//! an animation does not draw the tree again.

use std::cell::RefCell;
use std::collections::HashMap;
use std::fs::File;
use std::io::{Cursor, Read};
use std::path::Path;
use std::rc::Rc;
use std::sync::Arc;
use std::time::{Duration, Instant};

use gpui::{
    AppContext, Bounds, ContentMask, Context, Corners, Entity, Pixels, Render, RenderImage, SMOOTH_SVG_SCALE_FACTOR,
    SharedString, Size, StyleRefinement, SvgRenderer, Task, Window, canvas, div, point, prelude::*, px, size,
};
use image::codecs::{gif::GifDecoder, webp::WebPDecoder};
use image::{AnimationDecoder, DynamicImage, Frame, ImageDecoder, ImageFormat, ImageReader};

use crate::link::{Link, Picture as Tree};
use crate::tree::{Kind, Node};
use crate::view::View;

const LARGEST_FILE: u64 = 128 << 20;
/// All the pictures of an animation are in memory at once.
const LARGEST_DECODED: u64 = 256 << 20;
/// The side of the largest texture that every GPU takes.
const LONGEST_SIDE: u32 = 8192;

struct Loaded {
    image: Arc<RenderImage>,
    size: Size<Pixels>,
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

    /// The file itself, when it is an SVG.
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
        // Some files say that a picture takes no time.
        let delay = |frame| Duration::from(image.delay(frame)).max(Duration::from_millis(10));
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

/// To drop one that loads ends its work.
enum Entry {
    Loading { _work: Task<()> },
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
    let (renderer, path) = (cx.svg_renderer(), file.clone());
    let work =
        cx.background_spawn(async move { read(Path::new(path.as_ref())).and_then(|bytes| decode(bytes, renderer)) });
    let work = cx.spawn(async move |view, cx| {
        let loaded = work.await;
        // The window is gone when this fails.
        let _ = view.update(cx, |view, cx| {
            view.images.finish(file, loaded);
            cx.notify();
        });
    });
    Entry::Loading { _work: work }
}

/// A pipe or a device could give bytes for ever, or none.
fn read(path: &Path) -> Option<Vec<u8>> {
    if !path.metadata().ok()?.is_file() {
        return None;
    }
    let mut bytes = Vec::new();
    File::open(path).ok()?.take(LARGEST_FILE + 1).read_to_end(&mut bytes).ok()?;
    (bytes.len() as u64 <= LARGEST_FILE).then_some(bytes)
}

fn decode(bytes: Vec<u8>, renderer: SvgRenderer) -> Option<Loaded> {
    let frames = match image::guess_format(&bytes) {
        Ok(ImageFormat::Gif) => animation(GifDecoder::new(Cursor::new(&bytes)).ok()?)?,
        Ok(ImageFormat::WebP) => {
            let decoder = WebPDecoder::new(Cursor::new(&bytes)).ok()?;
            if decoder.has_animation() { animation(decoder)? } else { vec![still(decoder)?] }
        }
        Ok(format) => vec![still(ImageReader::with_format(Cursor::new(&bytes), format).into_decoder().ok()?)?],
        Err(_) => {
            let image = renderer.render_single_frame(&bytes, 1.0).ok()?;
            let size = image.size(0).map(|side| px(side.0 as f32 / SMOOTH_SVG_SCALE_FACTOR));
            return Some(Loaded { image, size, svg: Some(bytes) });
        }
    };
    let image = Arc::new(RenderImage::new(frames));
    let size = image.size(0).map(|side| px(side.0 as f32));
    Some(Loaded { image, size, svg: None })
}

fn still(mut decoder: impl ImageDecoder) -> Option<Frame> {
    fits(decoder.dimensions(), 1)?;
    let orientation = decoder.orientation().ok()?;
    let mut image = DynamicImage::from_decoder(decoder).ok()?;
    image.apply_orientation(orientation);
    Some(blue_first(Frame::new(image.into_rgba8())))
}

fn animation<'a>(decoder: impl ImageDecoder + AnimationDecoder<'a>) -> Option<Vec<Frame>> {
    let dimensions = decoder.dimensions();
    let mut frames = Vec::new();
    fits(dimensions, 1)?;
    // A file that is cut short moves as far as it goes.
    for frame in decoder.into_frames().map_while(Result::ok) {
        frames.push(blue_first(frame));
        fits(dimensions, frames.len() as u64)?;
    }
    (!frames.is_empty()).then_some(frames)
}

fn fits((width, height): (u32, u32), count: u64) -> Option<()> {
    let bytes = u64::from(width) * u64::from(height) * 4 * count;
    (width.max(height) <= LONGEST_SIDE && bytes <= LARGEST_DECODED).then_some(())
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
    next: Option<Task<()>>,
}

impl Stage {
    pub fn new(link: Arc<Link>, cx: &mut Context<Self>) -> Self {
        let images = Images::default();
        let shared = images.clone();
        Stage { view: cx.new(|_| View::new(link, shared)), images, next: None }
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
        let (images, stage) = (self.images.clone(), cx.entity());
        let paint = move |_, _, window: &mut Window, cx: &mut gpui::App| {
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
    use super::*;

    #[test]
    fn refuses_a_device_and_what_is_too_large() {
        assert!(read(Path::new("/dev/zero")).is_none());
        assert!(fits((8192, 8192), 1).is_some());
        assert!(fits((8193, 1), 1).is_none());
        assert!(fits((4096, 4096), 5).is_none());
    }
}
