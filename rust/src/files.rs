//! The files that come from outside: those dropped on the window, and those chosen in a dialog of the system.

use std::io::{self, Write};
use std::os::fd::AsRawFd;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use gpui::{App, ExternalPaths, PathPromptOptions, Window};
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use url::Url;
use x11rb::protocol::xproto::{AtomEnum, ConnectionExt};

use crate::gpui_window_native::Question;

/// In units of 4 bytes, for the list of a drop.
const LARGEST_LIST: u32 = 4 << 20;

type Answer = Result<Vec<String>, String>;

/// What a dialog says, once. `bell` gets a byte with it, so that a task can wait on it.
pub struct Dialog {
    answer: Mutex<Option<Answer>>,
    bell: UnixStream,
    ringer: UnixStream,
}

impl Dialog {
    pub fn new() -> io::Result<Self> {
        let (bell, ringer) = UnixStream::pair()?;
        Ok(Dialog { answer: Mutex::default(), bell, ringer })
    }

    pub fn signal(&self) -> i64 {
        self.bell.as_raw_fd().into()
    }

    pub fn answered(&self) -> Answer {
        self.answer().clone().unwrap_or_else(|| Err("the dialog is still open".to_string()))
    }

    /// Only the first answer counts.
    pub fn give(&self, given: Answer) {
        let mut answer = self.answer();
        if answer.is_none() {
            *answer = Some(given);
            // Both ends live as long as `self`, and this is the only byte: the write cannot fail.
            let _ = (&self.ringer).write(&[1]);
        }
    }

    fn answer(&self) -> MutexGuard<'_, Option<Answer>> {
        self.answer.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// GPUI ends the thread on a zero byte, which no path has.
pub fn check(question: &Question) -> Result<(), String> {
    match question {
        Question::Save(folder, name) if folder.contains('\0') || name.contains('\0') => {
            Err("a path cannot have a zero byte".to_string())
        }
        _ => Ok(()),
    }
}

/// Opens the dialog, and answers when the user is done with it.
pub fn ask(question: &Question, dialog: Arc<Dialog>, cx: &mut App) {
    let choose = |directories: bool| PathPromptOptions {
        files: !directories,
        directories,
        multiple: !directories,
        prompt: None,
    };
    let (many, one) = match question {
        Question::Files => (Some(cx.prompt_for_paths(choose(false))), None),
        Question::Folder => (Some(cx.prompt_for_paths(choose(true))), None),
        Question::Save(folder, name) => (None, Some(cx.prompt_for_new_path(Path::new(folder), Some(name)))),
    };
    cx.spawn(async move |_| {
        let chosen = match (many, one) {
            (Some(many), _) => many.await.map(|paths| paths.map(Option::unwrap_or_default)),
            (_, Some(one)) => one.await.map(|path| path.map(|path| path.into_iter().collect())),
            _ => return,
        };
        dialog.give(match chosen {
            Ok(Ok(paths)) => paths.into_iter().map(text).collect(),
            Ok(Err(error)) => {
                #[cfg(target_os = "macos")]
                let why = "the system shows no file dialog";
                #[cfg(not(target_os = "macos"))]
                let why = "the system shows no file dialog, which needs xdg-desktop-portal";
                Err(format!("{why}: {error:#}"))
            }
            Err(_) => Err("the window is closed".to_string()),
        });
    })
    .detach();
}

fn text(path: PathBuf) -> Result<String, String> {
    path.into_os_string().into_string().map_err(|name| format!("a name that is not UTF-8: {}", name.to_string_lossy()))
}

/// The full paths of a drop. A name that is not UTF-8 is left out, as a string of the program cannot hold it.
///
/// GPUI 0.3.0 reads only the first 4 KB of the list on X11, and cuts a path in two. The list is still a property of the
/// window, so the source is not asked again. When it cannot be read there is no drop: GPUI's may have a wrong path.
pub fn dropped(paths: &ExternalPaths, window: &Window) -> Vec<String> {
    let paths = match x11_window(window) {
        Some(window) => take_list(window).unwrap_or_default().split(|byte| *byte == b'\n').filter_map(file).collect(),
        None => paths.paths().to_vec(),
    };
    paths.into_iter().filter_map(|path| text(path).ok()).collect()
}

/// Without it, a later source that refuses to give its list would drop the files of the drag that left.
pub fn left(window: &Window) {
    if let Some(window) = x11_window(window) {
        take_list(window);
    }
}

fn x11_window(window: &Window) -> Option<u32> {
    match HasWindowHandle::window_handle(window).ok()?.as_raw() {
        RawWindowHandle::Xcb(handle) => Some(handle.window.get()),
        _ => None,
    }
}

/// Reads the list and deletes it.
fn take_list(window: u32) -> Option<Vec<u8>> {
    let (x11, _) = x11rb::connect(None).ok()?;
    let atom = x11.intern_atom(true, b"XDND_DATA").ok()?.reply().ok()?.atom;
    let list = x11.get_property(false, window, atom, AtomEnum::ANY, 0, LARGEST_LIST).ok()?.reply().ok()?;
    // A list that stays does no harm to this drop.
    let _ = x11.delete_property(window, atom).map(|deleted| deleted.check());
    (list.bytes_after == 0).then_some(list.value)
}

/// `to_file_path` takes any scheme.
fn file(line: &[u8]) -> Option<PathBuf> {
    let url = Url::parse(std::str::from_utf8(line).ok()?).ok()?;
    if url.scheme() == "file" { url.to_file_path().ok() } else { None }
}
