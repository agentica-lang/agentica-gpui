//! The native side of `src/gpui.agc`: a window that shows the trees of `ui` and says what the user did with them.

#[rustfmt::skip]
mod gpui_window_native;
mod canvas;
mod files;
mod image;
mod link;
mod svg;
mod theme;
mod thread;
mod tree;
mod view;

use std::sync::Arc;

use agentica_native::{Env, Raise, ResourceArc};

use crate::files::Dialog;
use crate::gpui_window_native::{GpuiWindowNative, Line, Picture, Question, Said, module};
use crate::thread::Window;

struct GpuiWindow;

impl GpuiWindowNative for GpuiWindow {
    type Handle = Window;
    type Dialog = Arc<Dialog>;

    fn open_window(
        _env: Env<'_>,
        title: String,
        width: i64,
        height: i64,
    ) -> Result<Result<ResourceArc<Window>, String>, Raise> {
        Ok(Window::open(title, width, height).map(ResourceArc::new))
    }

    fn run_loop(_env: Env<'_>, window: ResourceArc<Window>) -> Result<(), Raise> {
        let (link, title, width, height) = (window.link.clone(), window.title.clone(), window.width, window.height);
        // The loop holds the link alone, so the free of the window when its task ends still runs and quits it.
        drop(window);
        crate::thread::run_main(title, width, height, link);
        Ok(())
    }

    fn wait_opened(_env: Env<'_>, window: ResourceArc<Window>) -> Result<Result<(), String>, Raise> {
        Ok(window.wait_opened())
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

    fn paint(_env: Env<'_>, window: ResourceArc<Window>, pictures: Vec<Picture>) -> Result<(), Raise> {
        window.link.paint(pictures);
        Ok(())
    }

    fn said(_env: Env<'_>, window: ResourceArc<Window>) -> Result<Result<Said, String>, Raise> {
        Ok(window.link.said())
    }

    fn ask(
        _env: Env<'_>,
        window: ResourceArc<Window>,
        question: Question,
    ) -> Result<Result<ResourceArc<Arc<Dialog>>, String>, Raise> {
        Ok(window.link.ask(question).map(ResourceArc::new))
    }

    fn answer_signal(_env: Env<'_>, dialog: ResourceArc<Arc<Dialog>>) -> Result<i64, Raise> {
        Ok(dialog.signal())
    }

    fn answered(_env: Env<'_>, dialog: ResourceArc<Arc<Dialog>>) -> Result<Result<Vec<String>, String>, Raise> {
        Ok(dialog.answered())
    }
}

agentica_native::export!(module::<GpuiWindow>());
