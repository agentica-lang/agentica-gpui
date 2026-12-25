//! The shapes of the canvases. As the pictures of `image.rs` they go over the tree, where it keeps a place for each, so
//! that a frame does not draw the tree again.

use std::cell::RefCell;
use std::rc::Rc;

use gpui::{
    Bounds, ContentMask, LineCap, Path, PathBuilder, PathStyle, Pixels, Point, SharedString, StrokeOptions, Window,
    canvas, fill, point, prelude::*, px, rgba, size,
};

use crate::gpui_window_native::Shape;
use crate::link::Shapes;

struct Placed {
    key: SharedString,
    bounds: Bounds<Pixels>,
    mask: ContentMask<Pixels>,
}

#[derive(Default)]
struct State {
    shapes: Shapes,
    placed: Vec<Placed>,
}

#[derive(Clone, Default)]
pub struct Canvases(Rc<RefCell<State>>);

impl Canvases {
    pub fn show(&self, shapes: Shapes) {
        self.0.borrow_mut().shapes = shapes;
    }

    /// The tree is about to be drawn, and each canvas in it says its place again.
    pub fn clear(&self) {
        self.0.borrow_mut().placed.clear();
    }

    /// The place of a canvas in the tree.
    pub fn room(&self, key: SharedString) -> impl IntoElement + use<> {
        let canvases = self.clone();
        let paint = move |bounds: Bounds<Pixels>, _, window: &mut Window, _: &mut gpui::App| {
            canvases.0.borrow_mut().placed.push(Placed { key, bounds, mask: window.content_mask() });
        };
        canvas(|_, _, _| (), paint).size_full()
    }

    pub fn paint(&self, window: &mut Window) {
        let state = self.0.borrow();
        for Placed { key, bounds, mask } in &state.placed {
            let Some(shapes) = state.shapes.get(key.as_ref()) else { continue };
            let mask = ContentMask { bounds: mask.bounds.intersect(bounds) };
            if mask.bounds.is_empty() {
                continue;
            }
            window.with_content_mask(Some(mask), |window| {
                shapes.iter().for_each(|shape| draw(shape, *bounds, window));
            });
        }
    }
}

/// `ui` leaves out the shapes that cannot be drawn: numbers that are not finite, and points that are no polygon.
fn draw(shape: &Shape, place: Bounds<Pixels>, window: &mut Window) {
    let sides = place.size;
    let short = sides.width.min(sides.height);
    let at = |x: f64, y: f64| place.origin + point(sides.width * x as f32, sides.height * y as f32);
    match *shape {
        Shape::Rect(x, y, width, height, radius, color) => {
            let size = size(sides.width * width as f32, sides.height * height as f32);
            rect(Bounds::new(at(x, y), size), short * radius as f32, color, window);
        }
        Shape::Circle(x, y, radius, color) => {
            let (middle, radius) = (at(x, y), short * radius as f32);
            let (left, right) = (middle - point(radius, px(0.0)), middle + point(radius, px(0.0)));
            let mut path = PathBuilder::fill();
            path.move_to(left);
            path.arc_to(point(radius, radius), px(0.0), false, true, right);
            path.arc_to(point(radius, radius), px(0.0), false, true, left);
            path.close();
            filled(path.build(), color, window);
        }
        Shape::Line(x1, y1, x2, y2, width, color) => {
            let stroke = StrokeOptions {
                line_width: (short * width as f32).into(),
                line_cap: LineCap::Round,
                ..Default::default()
            };
            let mut path = PathBuilder::default().with_style(PathStyle::Stroke(stroke));
            path.move_to(at(x1, y1));
            path.line_to(at(x2, y2));
            filled(path.build(), color, window);
        }
        Shape::Polygon(ref points, color) => {
            let points: Vec<Point<Pixels>> = points.as_chunks().0.iter().map(|&[x, y]| at(x, y)).collect();
            let mut path = PathBuilder::fill();
            path.add_polygon(&points, true);
            filled(path.build(), color, window);
        }
    }
}

/// GPUI moves the edges of a quad to whole pixels of the screen, and then one that is thinner than a pixel may be gone.
fn rect(bounds: Bounds<Pixels>, radius: Pixels, argb: i64, window: &mut Window) {
    let thin = bounds.size.width.min(bounds.size.height);
    if thin * window.scale_factor() < px(1.0) {
        let mut path = PathBuilder::fill();
        path.add_polygon(&[bounds.origin, bounds.top_right(), bounds.bottom_right(), bounds.bottom_left()], true);
        return filled(path.build(), argb, window);
    }
    window.paint_quad(fill(bounds, color(argb)).corner_radii(radius.min(thin / 2.0)));
}

/// A shape that is too small or too flat to have an outline is left out.
fn filled<E>(path: Result<Path, E>, argb: i64, window: &mut Window) {
    if let Ok(path) = path {
        window.paint_path(path, color(argb));
    }
}

/// From 0xAARRGGBB; GPUI has the alpha last.
fn color(argb: i64) -> gpui::Rgba {
    rgba((argb as u32).rotate_left(8))
}
