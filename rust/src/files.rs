//! The files that come from outside: those dropped on the window, and those chosen in a dialog of the system.

use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use gpui::{App, ExternalPaths, PathPromptOptions, Task, Window};

use crate::bell::{End, descriptor, pair};
use crate::gpui_window_native::Question;

type Answer = Result<Vec<String>, String>;

/// What a dialog says, or a window that opens, once. `bell` gets a byte with it, so that a task can wait on it.
pub struct Dialog {
    answer: Mutex<Option<Answer>>,
    bell: End,
    ringer: End,
}

impl Dialog {
    pub fn new() -> io::Result<Self> {
        let (bell, ringer) = pair()?;
        Ok(Dialog { answer: Mutex::default(), bell, ringer })
    }

    pub fn signal(&self) -> i64 {
        descriptor(&self.bell)
    }

    pub fn answered(&self) -> Answer {
        self.answer().clone().unwrap_or_else(|| Err("there is no answer yet".to_string()))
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

/// Opens the dialog, and answers when the user is done with it, as long as the task is kept.
pub fn ask(question: &Question, dialog: Arc<Dialog>, cx: &mut App) -> Task<()> {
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
                #[cfg(not(target_os = "linux"))]
                let why = "the system shows no file dialog";
                #[cfg(target_os = "linux")]
                let why = "the system shows no file dialog, which needs xdg-desktop-portal";
                Err(format!("{why}: {error:#}"))
            }
            Err(_) => Err("the window is closed".to_string()),
        });
    })
}

fn text(path: PathBuf) -> Result<String, String> {
    let text = path.into_os_string().into_string();
    // As `Path` and `Dir` of Agentica give them.
    #[cfg(windows)]
    let text = text.map(|text| text.replace('\\', "/"));
    text.map_err(|name| format!("a name that is not UTF-8: {}", name.to_string_lossy()))
}

/// The full paths of a drop. A name that is not UTF-8 is left out, as a string of the program cannot hold it.
pub fn dropped(paths: &ExternalPaths, _window: &Window) -> Vec<String> {
    #[cfg(target_os = "linux")]
    let paths = crate::x11::dropped(_window).unwrap_or_else(|| paths.paths().to_vec());
    #[cfg(not(target_os = "linux"))]
    let paths = paths.paths().to_vec();
    paths.into_iter().filter_map(|path| text(path).ok()).collect()
}
