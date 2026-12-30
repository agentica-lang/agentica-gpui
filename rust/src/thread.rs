//! The one place that enters GPUI's loop. On Linux and Windows it runs on a thread of its own; on macOS it runs
//! on the main thread, inside the `main def` that `Gpui.open` spawns for it (`run_loop` in `src/gpui.agc`), which macOS
//! needs.

#[cfg(target_os = "linux")]
use std::ffi::OsString;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::Arc;
use std::thread::JoinHandle;
#[cfg(target_os = "macos")]
use std::time::{Duration, Instant};

#[cfg(target_os = "macos")]
use gpui::WindowingRequest;
use gpui::{
    App, AppContext, AsyncApp, Bounds, QuitMode, Task, TitlebarOptions, WindowBounds, WindowHandle, WindowOptions, px,
    size,
};
#[cfg(target_os = "linux")]
use gpui::{GraphicalEnvironment, WindowingModes};

use crate::files;
use crate::image::Stage;
use crate::link::{Link, Order};

const LARGEST: i64 = 16_384;
#[cfg(not(target_os = "macos"))]
const STACK: usize = 16 << 20;
/// How long the loop goes on, at most, for its windows to leave the screen.
#[cfg(target_os = "macos")]
const LEAVE: Duration = Duration::from_secs(2);

pub struct Window {
    pub link: Arc<Link>,
    thread: Option<JoinHandle<()>>,
}

// GPUI starts AppKit once per process. The link is weak, and `run_loop` takes no handle: a window that nobody has any
// more is not opened, and its `Drop` can end the loop.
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
        #[cfg(target_os = "linux")]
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
            let spawned = std::thread::Builder::new()
                .name("gpui".to_string())
                .stack_size(STACK)
                .spawn(move || drive(title, width, height, shared));
            Some(spawned.map_err(|error| error.to_string())?)
        };
        #[cfg(target_os = "macos")]
        let thread = {
            START
                .set(Start { title, width, height, link: Arc::downgrade(&link) })
                .map_err(|_| "on macOS a program opens one window, and this one did, or tried to".to_string())?;
            None
        };
        Ok(Window { link, thread })
    }
}

impl Drop for Window {
    fn drop(&mut self) {
        self.link.quit();
        // GPUI takes some 0.1 s to start, and a thread of the VM may run this: only a window that opened is waited for.
        if let Some(thread) = self.thread.take()
            && self.link.opening.answered().is_ok()
        {
            // A panic of the thread was caught there.
            let _ = thread.join();
        }
    }
}

pub fn run_main() {
    #[cfg(target_os = "macos")]
    if let Some(start) = START.get()
        && let Some(link) = start.link.upgrade()
        && !link.quitting()
    {
        let asked = crate::mac::on_terminate(|| {
            if let Some(link) = START.get().and_then(|start| start.link.upgrade()) {
                link.close();
                link.quit();
            }
        });
        if let Err(why) = asked {
            return link.opening.give(Err(why.to_string()));
        }
        drive(start.title.clone(), start.width, start.height, link);
        crate::mac::forget_app();
    }
}

/// A panic on macOS and Windows mostly ends the process and does not come here: the system calls GPUI through functions
/// of C.
fn drive(title: String, width: i64, height: i64, link: Arc<Link>) {
    let ran = catch_unwind(AssertUnwindSafe(|| run(title, width as f32, height as f32, link.clone())));
    let reason = match ran {
        Ok(()) => "GPUI stopped before the window opened".to_string(),
        Err(panic) => match panic.downcast::<String>() {
            Ok(text) => *text,
            Err(panic) => panic.downcast_ref::<&str>().unwrap_or(&"GPUI failed").to_string(),
        },
    };
    link.opening.give(Err(reason));
    link.close();
    link.quit();
}

fn run(title: String, width: f32, height: f32, link: Arc<Link>) {
    crate::diary::start();
    #[cfg(windows)]
    crate::win::draw_in_real_pixels();
    // At its start GPUI takes XDG_ACTIVATION_TOKEN and WAYLAND_SOCKET out of the environment, when they are set, beside
    // the threads of the VM: open the window before the work that reads the environment.
    #[cfg(not(target_os = "linux"))]
    let app = gpui_platform::application();
    #[cfg(target_os = "linux")]
    let app = gpui_platform::linux(WindowingModes::WAYLAND | WindowingModes::X11);
    app.with_quit_mode(QuitMode::Explicit).run(move |cx: &mut App| {
        // The opener may have gone while the system started the app.
        if link.quitting() {
            return cx.spawn(async move |cx| end(cx)).detach();
        }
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
            match window.await {
                Ok(window) => serve(window, &link, cx).await,
                Err(error) => link.opening.give(Err(format!("{error:#}"))),
            }
            end(cx);
        })
        .detach();
    });
}

/// Gives the window its orders, until it is closed or the program lets go of it.
async fn serve(window: WindowHandle<Stage>, link: &Link, cx: &mut AsyncApp) {
    // An app that a terminal starts stays behind it. A window that closed meanwhile ends the loop below.
    #[cfg(target_os = "macos")]
    let _ = window.update(cx, |_, window, cx| {
        cx.activate(true);
        window.activate_window();
    });
    link.opening.give(Ok(Vec::new()));
    // On Windows a dialog that is open goes when its task does, before the loop ends.
    let mut dialogs = Vec::new();
    loop {
        let shown = match link.order().await {
            Order::Show(picture) => window.update(cx, |stage, _, cx| stage.show(picture, cx)),
            Order::Paint(shapes) => window.update(cx, |stage, _, cx| stage.paint(shapes, cx)),
            Order::Ask(question, dialog) => {
                dialogs.retain(|asked: &Task<()>| !asked.is_ready());
                dialogs.push(cx.update(|cx| files::ask(&question, dialog, cx)));
                Ok(())
            }
            Order::Quit => return,
        };
        if shown.is_err() {
            return;
        }
    }
}

#[cfg(not(target_os = "macos"))]
fn end(cx: &mut AsyncApp) {
    cx.update(|cx| cx.quit());
}

/// `App::quit` ends the process on macOS. This does what it does before that, and then `run` returns.
#[cfg(target_os = "macos")]
fn end(cx: &mut AsyncApp) {
    cx.update(|cx| cx.shutdown());
    // A window closes in a task that `shutdown` put in the main queue, and this one comes after it. On macOS 26 the
    // system still listed the window 30 s after a loop that ended right then.
    cx.spawn(async |cx| {
        let limit = Instant::now() + LEAVE;
        loop {
            crate::mac::close_dialogs();
            // Always one turn: a window that is minimized or in another space is not on the screen.
            cx.background_executor().timer(Duration::from_millis(50)).await;
            if !crate::mac::on_screen() || Instant::now() > limit {
                break;
            }
        }
        // The program may go on for long: no icon in the Dock that does not answer. Only now, as GPUI wants no window
        // open for it and knows nothing of one that is still to close.
        cx.update(|cx| cx.request_windowing(WindowingRequest::Headless).detach());
        crate::mac::stop();
    })
    .detach();
}

#[cfg(all(test, target_os = "macos"))]
#[test]
fn a_program_opens_one_window_and_a_dropped_one_never_opens() {
    let owner = Window::open("first".into(), 100, 100).unwrap();
    assert!(Window::open("second".into(), 100, 100).is_err());
    let link = START.get().unwrap().link.upgrade().unwrap();
    drop(owner);
    assert!(link.quitting());
    drop(link);
    // With a window to open, this would panic: the test is not on the main thread.
    run_main();
    assert!(Window::open("later".into(), 100, 100).is_err());
}
