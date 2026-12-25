//! The native side of `src/gpui.agc`: a window that shows the trees of `ui` and says what the user did with them.

#[rustfmt::skip]
mod gpui_window_native;
mod image;
mod link;
mod svg;
mod theme;
mod thread;
mod tree;
mod view;

use agentica_native::{Env, Raise, ResourceArc};

use crate::gpui_window_native::{GpuiWindowNative, Line, Said, module};
use crate::thread::Window;

struct GpuiWindow;

impl GpuiWindowNative for GpuiWindow {
    type Window = Window;

    fn open_window(
        _env: Env<'_>,
        title: String,
        width: i64,
        height: i64,
    ) -> Result<Result<ResourceArc<Window>, String>, Raise> {
        Ok(Window::open(title, width, height).map(ResourceArc::new))
    }

    fn signal(_env: Env<'_>, window: ResourceArc<Window>) -> Result<i64, Raise> {
        Ok(window.link.signal())
    }

    fn show(
        _env: Env<'_>,
        window: ResourceArc<Window>,
        lines: Option<Vec<Line>>,
        heard: i64,
    ) -> Result<Result<i64, String>, Raise> {
        Ok(lines.map(tree::tree).transpose().and_then(|root| window.link.show(root, heard)))
    }

    fn said(_env: Env<'_>, window: ResourceArc<Window>) -> Result<Result<Said, String>, Raise> {
        Ok(window.link.said())
    }
}

agentica_native::export!(module::<GpuiWindow>());
