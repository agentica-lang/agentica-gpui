//! Which SVG files are drawn. usvg and resvg trust their file: they read the paths that it names, and a few lines can ask
//! for more memory or time than there is. So only plain shapes pass, and only as many as the size of the picture allows.

use gpui::{Pixels, SMOOTH_SVG_SCALE_FACTOR, Size, px, size};
use usvg::roxmltree::{Document, ParsingOptions};
use usvg::{Group, Node, Options, Tree};

use crate::image::fits;

/// An icon is read and painted once more on the thread of the window.
pub const LARGEST_ICON: usize = 64 << 10;
const LARGEST_TEXT: usize = 1 << 20;
/// Pixels that all the shapes would paint if each one covered the picture.
const MOST_PAINT: u64 = 1 << 35;
/// Those that read a file, or that repeat what others hold.
const REFUSED: [&str; 8] = ["image", "use", "text", "pattern", "marker", "mask", "clipPath", "filter"];

/// usvg and resvg call themselves for each level, and some 700 are too many for the stack of a thread.
const DEEPEST: usize = 100;

/// The size of a file that is safe to draw. A compressed one is no text.
pub fn size_of(bytes: &[u8]) -> Option<Size<Pixels>> {
    let text = std::str::from_utf8(bytes).ok().filter(|text| text.len() <= LARGEST_TEXT)?;
    if text.contains("<!ENTITY") {
        return None;
    }
    let document =
        Document::parse_with_options(text, ParsingOptions { allow_dtd: true, ..Default::default() }).ok()?;
    if !plain(&document) {
        return None;
    }

    let tree = Tree::from_xmltree(&document, &Options::default()).ok()?;
    let (width, height) = (tree.size().width(), tree.size().height());
    let side = |side: f32| (side * SMOOTH_SVG_SCALE_FACTOR).ceil() as u32;
    let mut shapes = 0;
    let layers = 1 + layers(tree.root(), &mut shapes)?;
    fits((side(width), side(height)), layers)?;
    let paint = u64::from(side(width)) * u64::from(side(height)) * shapes;
    (paint <= MOST_PAINT).then(|| size(px(width), px(height)))
}

fn plain(document: &Document) -> bool {
    let mut nodes = vec![(document.root(), 0)];
    while let Some((node, depth)) = nodes.pop() {
        if depth > DEEPEST || REFUSED.contains(&node.tag_name().name()) {
            return false;
        }
        nodes.extend(node.children().map(|child| (child, depth + 1)));
    }
    true
}

/// How many pictures are in memory at once: a group that is painted by itself has one until it ends. None when a style
/// has a filter. It adds the shapes to `shapes`.
fn layers(group: &Group, shapes: &mut u64) -> Option<u64> {
    if !group.filters().is_empty() {
        return None;
    }
    let mut inside = 0;
    for node in group.children() {
        *shapes += 1;
        if let Node::Group(group) = node {
            inside = inside.max(layers(group, shapes)?);
        }
    }
    Some(inside + u64::from(group.should_isolate()))
}
