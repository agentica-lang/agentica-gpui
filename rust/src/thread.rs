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
    thread: Option<JoinHandle<()>>,
}

// AppKit can run once per process. Never pass the owner handle to the blocking main call:
// the VM would hold it until the loop returned, preventing Drop from requesting shutdown.
#[cfg(target_os = "macos")]
struct Start {
    title: String,
    width: i64,
    height: i64,
    link: std::sync::Weak<Link>,
}

#[cfg(target_os = "macos")]
static START: std::sync::OnceLock<Start> = std::sync::OnceLock::new();

impl Window {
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
            Some(
                std::thread::Builder::new()
                    .name("gpui".to_string())
                    .stack_size(STACK)
                    .spawn(move || drive(title, width, height, shared))
                    .map_err(|error| error.to_string())?,
            )
        };
        #[cfg(target_os = "macos")]
        let thread = {
            START
                .set(Start { title, width, height, link: Arc::downgrade(&link) })
                .map_err(|_| "macOS supports only one GPUI window per process".to_string())?;
            None
        };
        let window = Window { link, thread };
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

pub fn run_main() {
    #[cfg(target_os = "macos")]
    if let Some(start) = START.get()
        && let Some(link) = start.link.upgrade()
    {
        drive(start.title.clone(), start.width, start.height, link);
    }
}

fn drive(title: String, width: i64, height: i64, link: Arc<Link>) {
    let ran = catch_unwind(AssertUnwindSafe(|| run(title, width as f32, height as f32, link.clone())));
    // Also release the opener if GPUI returned without invoking its launch callback.
    let reason = ran
        .err()
        .and_then(|p| p.downcast::<String>().ok())
        .map(|s| *s)
        .unwrap_or_else(|| "GPUI stopped before the window opened".to_string());
    link.opened(Err(reason));
    link.close();
    link.quit();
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

#[cfg(all(test, target_os = "macos"))]
#[test]
fn one_window_and_owner_shutdown_without_appkit() {
    let owner = Window::open("first".into(), 100, 100).unwrap();
    let link = START.get().unwrap().link.upgrade().unwrap();
    assert!(Window::open("second".into(), 100, 100).is_err());
    drop(owner);
    assert!(link.ask(crate::gpui_window_native::Question::Files).is_err());
    assert!(Window::open("later".into(), 100, 100).is_err());
}
