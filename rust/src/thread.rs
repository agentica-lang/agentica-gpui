//! The one place that enters GPUI's loop. It runs on a thread of its own here; macOS will need the main thread.

use std::ffi::OsString;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::Arc;
use std::sync::mpsc::{Sender, channel};
use std::thread::JoinHandle;

use gpui::{
    App, AppContext, Bounds, GraphicalEnvironment, QuitMode, TitlebarOptions, WindowBounds, WindowOptions,
    WindowingModes, px, size,
};

use crate::files;
use crate::image::Stage;
use crate::link::{Link, Order};

const LARGEST: i64 = 16_384;
const STACK: usize = 16 << 20;

pub struct Window {
    pub link: Arc<Link>,
    thread: Option<JoinHandle<()>>,
}

impl Window {
    /// Waits until the window is there.
    pub fn open(title: String, width: i64, height: i64) -> Result<Self, String> {
        if !(1..=LARGEST).contains(&width) || !(1..=LARGEST).contains(&height) {
            return Err(format!("a window cannot be {width} by {height}"));
        }
        let display = GraphicalEnvironment::detect();
        let is_set = |name: &Option<OsString>| name.as_ref().is_some_and(|name| !name.is_empty());
        if !is_set(&display.wayland_display) && !is_set(&display.x11_display) {
            return Err("there is no display: neither WAYLAND_DISPLAY nor DISPLAY is set".to_string());
        }

        let link = Arc::new(Link::new().map_err(|error| error.to_string())?);
        let (opened, open) = channel();
        let shared = link.clone();
        let thread = std::thread::Builder::new()
            .name("gpui".to_string())
            .stack_size(STACK)
            .spawn(move || {
                let (failed, closing) = (opened.clone(), shared.clone());
                let ran = catch_unwind(AssertUnwindSafe(|| run(title, width as f32, height as f32, shared, opened)));
                closing.close();
                closing.quit();
                if let Err(payload) = ran {
                    let reason = payload.downcast_ref::<String>().map_or("GPUI stopped", |reason| reason);
                    let _ = failed.send(Err(reason.to_string()));
                }
            })
            .map_err(|error| error.to_string())?;
        let window = Window { link, thread: Some(thread) };
        open.recv().unwrap_or_else(|_| Err("GPUI stopped before the window opened".to_string()))?;
        Ok(window)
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

fn run(title: String, width: f32, height: f32, link: Arc<Link>, opened: Sender<Result<(), String>>) {
    // At its start GPUI takes XDG_ACTIVATION_TOKEN and WAYLAND_SOCKET out of the environment, when they are set, beside
    // the threads of the VM: open the window before the work that reads the environment.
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
        cx.spawn(async move |cx| {
            let window = match window.await {
                Ok(window) => window,
                Err(error) => {
                    let _ = opened.send(Err(format!("{error:#}")));
                    cx.update(|cx| cx.quit());
                    return;
                }
            };
            let _ = opened.send(Ok(()));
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
