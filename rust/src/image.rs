//! The pictures of a tree. The tree keeps a place for each, and `Stage` paints them over it, so that the next picture of
//! an animation does not draw the tree again.

use std::cell::RefCell;
use std::collections::HashMap;
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::Arc;
use std::time::{Duration, Instant};

use gpui::{
    AppContext, Bounds, ContentMask, Context, Corners, Entity, ImgResourceLoader, Pixels, Render, RenderImage,
    Resource, SharedString, Size, StyleRefinement, Task, Window, canvas, div, point, prelude::*, px, size,
};

use crate::link::{Link, Picture as Tree};
use crate::tree::{Kind, Node};
use crate::view::View;

/// Files that left the tree and keep their pictures, for an app that goes from one to another and back.
const KEPT: usize = 4;
const CORNER: Pixels = px(8.0);

#[derive(Clone)]
pub struct Picture {
    image: Arc<RenderImage>,
    since: Instant,
}

impl Picture {
    pub fn size(&self) -> Size<Pixels> {
        self.image.size(0).map(|side| px(side.0 as f32))
    }

    /// The picture for now, and how long it stays.
    fn frame(&self) -> (usize, Option<Duration>) {
        let count = self.image.frame_count();
        // Some files say that a picture takes no time.
        let delay = |frame| Duration::from(self.image.delay(frame)).max(Duration::from_millis(10));
        let whole: Duration = (0..count).map(delay).sum();
        if count < 2 {
            return (0, None);
        }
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

struct Placed {
    picture: Picture,
    bounds: Bounds<Pixels>,
    mask: ContentMask<Pixels>,
}

#[derive(Default)]
struct State {
    /// By file, the last one used at the end. A file with no picture failed.
    files: Vec<(SharedString, Option<Arc<RenderImage>>)>,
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
        let mut before = std::mem::take(&mut state.files);
        for file in nodes.iter().map(|node| &node.texts[0]) {
            if state.files.iter().any(|(name, _)| name == file) {
                continue;
            }
            before.retain(|(name, _)| name != file);
            let Some(loaded) = window.use_asset::<ImgResourceLoader>(&resource(file), cx) else { continue };
            state.files.push((file.clone(), loaded.ok().filter(|image| image.frame_count() > 0)));
        }
        for (file, image) in before.drain(..before.len().saturating_sub(KEPT)) {
            cx.remove_asset::<ImgResourceLoader>(&resource(&file));
            if let Some(image) = image {
                cx.drop_image(image, Some(window));
            }
        }
        before.append(&mut state.files);
        state.files = before;

        let mut last = std::mem::take(&mut state.places);
        for node in nodes {
            let shown = last.remove(&node.place);
            let picture = match state.files.iter().find(|(name, _)| *name == node.texts[0]) {
                Some((_, None)) => None,
                Some((_, Some(image))) => shown
                    .filter(|picture| Arc::ptr_eq(&picture.image, image))
                    .or_else(|| Some(Picture { image: image.clone(), since: Instant::now() })),
                None => shown,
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
            None if state.files.iter().any(|(name, _)| *name == node.texts[0]) => Load::Failed,
            None => Load::Waiting,
        }
    }

    /// Gives how long the pictures that it paints stay.
    fn paint(&self, window: &mut Window) -> Option<Duration> {
        let mut next: Option<Duration> = None;
        for Placed { picture, bounds, mask } in &self.0.borrow().placed {
            let (frame, stays) = picture.frame();
            next = next.into_iter().chain(stays).min();
            let corners = Corners::all(CORNER);
            window.with_content_mask(Some(*mask), |window| {
                // Only a picture larger than the GPU takes fails, and its place stays empty.
                let _ = window.paint_image(*bounds, *bounds, corners, picture.image.clone(), frame, false);
            });
        }
        next
    }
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

fn resource(file: &SharedString) -> Resource {
    Resource::Path(PathBuf::from(file.as_ref()).into())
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
