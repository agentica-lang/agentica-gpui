//! Which SVG files are drawn. usvg and resvg trust their file: they read the paths that it names, and a few lines can ask
//! for more memory or time than there is. So only plain shapes pass, and only as many as the size of the picture allows.

use gpui::{Pixels, SMOOTH_SVG_SCALE_FACTOR, Size, px, size};
use usvg::{Group, Node, Options, Tree};

use crate::image::fits;

/// An icon is read and painted once more on the thread of the window.
pub const LARGEST_ICON: usize = 64 << 10;
const LARGEST_TEXT: usize = 1 << 20;
/// Pixels that all the shapes would paint if each one covered the picture.
const MOST_PAINT: u64 = 1 << 35;
/// Those that read a file, or that repeat what others hold.
const REFUSED: [&str; 8] = ["image", "use", "text", "pattern", "marker", "mask", "clipPath", "filter"];

/// The size of a file that is safe to draw. A compressed one is no text.
pub fn size_of(bytes: &[u8]) -> Option<Size<Pixels>> {
    let text = std::str::from_utf8(bytes).ok().filter(|text| text.len() <= LARGEST_TEXT)?;
    // An entity could hide any element.
    if text.contains("<!ENTITY") || text.split('<').any(refused) {
        return None;
    }

    let tree = Tree::from_str(text, &Options::default()).ok()?;
    let (width, height) = (tree.size().width(), tree.size().height());
    let side = |side: f32| (side * SMOOTH_SVG_SCALE_FACTOR).ceil() as u32;
    let (mut shapes, mut layers) = (0, 1);
    count(tree.root(), &mut shapes, &mut layers);
    fits((side(width), side(height)), layers)?;
    let paint = u64::from(side(width)) * u64::from(side(height)) * shapes;
    (paint <= MOST_PAINT).then(|| size(px(width), px(height)))
}

/// `tag` starts after its `<`.
fn refused(tag: &str) -> bool {
    let name = tag.split(|c: char| c.is_whitespace() || c == '/' || c == '>').next().unwrap_or_default();
    REFUSED.contains(&name.rsplit(':').next().unwrap_or_default())
}

/// A group that is painted by itself takes a picture of its own.
fn count(group: &Group, shapes: &mut u64, layers: &mut u64) {
    *layers += u64::from(group.should_isolate());
    for node in group.children() {
        *shapes += 1;
        if let Node::Group(group) = node {
            count(group, shapes, layers);
        }
    }
}
