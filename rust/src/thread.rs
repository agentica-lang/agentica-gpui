//! The one place that enters GPUI's loop. On Linux it runs on a thread of its own; on macOS it runs on the main
//! thread, inside the `main def` that the program spawns for it (`run_loop` in `src/gpui.agc`), which macOS needs.

#[cfg(not(target_os = "macos"))]
use std::ffi::OsString;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::Arc;
use std::thread::JoinHandle;

use gpui::{App, AppContext, Bounds, QuitMode, TitlebarOptions, WindowBounds, WindowOptions, px, size};
#[cfg(not(target_os = "macos"))]
use gpui::{GraphicalEnvironment, WindowingModes};

use crate::files;
use crate::image::Stage;
use crate::link::{Link, Order};

const LARGEST: i64 = 16_384;
#[cfg(not(target_os = "macos"))]
const STACK: usize = 16 << 20;

pub struct Window {
    pub link: Arc<Link>,
    pub title: String,
    pub width: i64,
    pub height: i64,
    thread: Option<JoinHandle<()>>,
}

impl Window {
    /// Waits until the window is there.
    pub fn open(title: String, width: i64, height: i64) -> Result<Self, String> {
        if !(1..=LARGEST).contains(&width) || !(1..=LARGEST).contains(&height) {
            return Err(format!("a window cannot be {width} by {height}"));
        }
        #[cfg(not(target_os = "macos"))]
        {
            let display = GraphicalEnvironment::detect();
            let is_set = |name: &Option<OsString>| name.as_ref().is_some_and(|name| !name.is_empty());
            if !is_set(&display.wayland_display) && !is_set(&display.x11_display) {
                return Err("there is no display: neither WAYLAND_DISPLAY nor DISPLAY is set".to_string());
            }
        }

        let link = Arc::new(Link::new().map_err(|error| error.to_string())?);
        #[cfg(not(target_os = "macos"))]
        let thread = {
            let shared = link.clone();
            let shown = link.clone();
            let (title, width, height) = (title.clone(), width, height);
            Some(
                std::thread::Builder::new()
                    .name("gpui".to_string())
                    .stack_size(STACK)
                    .spawn(move || {
                        let ran = catch_unwind(AssertUnwindSafe(|| run(title, width as f32, height as f32, shared)));
                        shown.close();
                        shown.quit();
                        if let Err(payload) = ran {
                            let reason = payload.downcast_ref::<String>().map_or("GPUI stopped", |reason| reason);
                            shown.opened(Err(reason.to_string()));
                        }
                    })
                    .map_err(|error| error.to_string())?,
            )
        };
        #[cfg(target_os = "macos")]
        let thread = None;
        let window = Window { link, title, width, height, thread };
        // On macOS the loop has not begun: `wait_opened` (called from `Gpui.open` after spawning it) waits for it.
        #[cfg(not(target_os = "macos"))]
        window.link.wait_opened()?;
        Ok(window)
    }

    /// Waits until the loop has the window open, or gives the error it gave.
    pub fn wait_opened(&self) -> Result<(), String> {
        self.link.wait_opened()
    }
}

impl Drop for Window {
    fn drop(&mut self) {
        self.link.quit();
        if let Some(thread) = self.thread.take() {
            // A panic of the thread was caught there.
            let _ = thread.join();
        }
    }
}

/// Runs the loop on the main thread, where macOS needs it. Elsewhere the loop already runs since `open` opened
/// the window on its own thread, and there is nothing to do: this is the `main def` of `run_loop` in the `.agc`.
pub fn run_main(title: String, width: i64, height: i64, link: Arc<Link>) {
    #[cfg(target_os = "macos")]
    {
        // No other `main def` of this module waits while this one runs, and the window's own free quits the loop
        // through `link`, so no main job is left for a drain here.
        let closing = link.clone();
        let ran = catch_unwind(AssertUnwindSafe(|| run(title, width as f32, height as f32, link)));
        closing.close();
        closing.quit();
        if let Err(payload) = ran {
            let reason = payload.downcast_ref::<String>().map_or("GPUI stopped", |reason| reason);
            closing.opened(Err(reason.to_string()));
        }
    }
    #[cfg(not(target_os = "macos"))]
    {
        let _ = (title, width, height, link);
    }
}

fn run(title: String, width: f32, height: f32, link: Arc<Link>) {
    // At its start GPUI takes XDG_ACTIVATION_TOKEN and WAYLAND_SOCKET out of the environment, when they are set, beside
    // the threads of the VM: open the window before the work that reads the environment.
    #[cfg(target_os = "macos")]
    let app = gpui_platform::application();
    #[cfg(not(target_os = "macos"))]
    let app = gpui_platform::linux(WindowingModes::WAYLAND | WindowingModes::X11);
    app.with_quit_mode(QuitMode::Explicit).run(move |cx: &mut App| {
        let closing = link.clone();
        // Ends the task below, which holds the app, and it ends the loop.
        cx.on_window_closed(move |_, _| {
            closing.close();
            closing.quit();
        })
        .detach();

        let options = WindowOptions {
            window_bounds: Some(WindowBounds::Windowed(Bounds::centered(None, size(px(width), px(height)), cx))),
            titlebar: Some(TitlebarOptions { title: Some(title.into()), ..Default::default() }),
            ..Default::default()
        };
        let shown = link.clone();
        let window = cx.open_window(options, move |window, cx| {
            window.observe_window_appearance(|window, _| window.refresh()).detach();
            cx.new(|cx| Stage::new(shown, cx))
        });
        let opening = link.clone();
        cx.spawn(async move |cx| {
            let window = match window.await {
                Ok(window) => window,
                Err(error) => {
                    opening.opened(Err(format!("{error:#}")));
                    cx.update(|cx| cx.quit());
                    return;
                }
            };
            // A terminal launch can leave the terminal active even after AppKit shows the window.
            #[cfg(target_os = "macos")]
            if let Err(error) = window.update(cx, |_, window, cx| {
                cx.activate(true);
                window.activate_window();
            }) {
                opening.opened(Err(format!("{error:#}")));
                cx.update(|cx| cx.quit());
                return;
            }
            opening.opened(Ok(()));
            loop {
                match link.order().await {
                    Order::Show(picture) => {
                        if window.update(cx, |stage, _, cx| stage.show(picture, cx)).is_err() {
                            break;
                        }
                    }
                    Order::Paint(shapes) => {
                        if window.update(cx, |stage, _, cx| stage.paint(shapes, cx)).is_err() {
                            break;
                        }
                    }
                    Order::Ask(question, dialog) => cx.update(|cx| files::ask(&question, dialog, cx)),
                    Order::Quit => break,
                }
            }
            cx.update(|cx| cx.quit());
        })
        .detach();
    });
}
