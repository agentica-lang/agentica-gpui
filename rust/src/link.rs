//! What the tasks of the program and the thread of the window share.

use std::collections::{HashMap, VecDeque};
use std::future::poll_fn;
use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::net::UnixStream;
use std::sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError, Weak};
use std::task::{Poll, Waker};
use std::time::{Duration, Instant};

use crate::files::{Dialog, check};
use crate::gpui_window_native::{Picture as Painted, Question, Said, Shape};
use crate::tree::Node;

/// How long an app has to end by itself once its window is closed.
const GRACE: Duration = Duration::from_secs(1);
const CLOSED: &str = "the window is closed";

/// A tree to show. A tree equal to the last one has the same `root`.
#[derive(Clone)]
pub struct Picture {
    pub root: Arc<Node>,
    pub version: i64,
    pub heard: i64,
}

/// What each canvas shows, by its key.
pub type Shapes = HashMap<String, Arc<Vec<Shape>>>;

pub enum Order {
    Paint(Shapes),
    Show(Picture),
    Ask(Question, Arc<Dialog>),
    Quit,
}

/// `bell` holds one byte while `events` is not empty, so that a task can wait on it.
pub struct Link {
    state: Mutex<State>,
    bell: UnixStream,
    ringer: UnixStream,
    /// What the loop said of opening the window, once it knows.
    opened: Mutex<Option<Result<(), String>>>,
    opening: Condvar,
}

#[derive(Default)]
struct State {
    picture: Option<Picture>,
    fresh: bool,
    /// Of the canvases of the last tree, and of the next one, whose shapes come before it.
    shapes: Shapes,
    painted: bool,
    quit: bool,
    waker: Option<Waker>,
    events: VecDeque<Said>,
    serial: i64,
    closed: Option<Instant>,
    questions: VecDeque<(Question, Arc<Dialog>)>,
    asked: Vec<Weak<Dialog>>,
}

impl Link {
    pub fn new() -> io::Result<Self> {
        let (bell, ringer) = UnixStream::pair()?;
        bell.set_nonblocking(true)?;
        ringer.set_nonblocking(true)?;
        Ok(Link { state: Mutex::default(), bell, ringer, opened: Mutex::default(), opening: Condvar::new() })
    }

    /// Says, once, whether the loop opened the window.
    pub fn opened(&self, result: Result<(), String>) {
        {
            let mut opened = self.opened.lock().unwrap_or_else(PoisonError::into_inner);
            if opened.is_none() {
                *opened = Some(result);
            }
        }
        self.opening.notify_all();
    }

    /// Waits until the loop says whether it opened the window.
    pub fn wait_opened(&self) -> Result<(), String> {
        let mut opened = self.opened.lock().unwrap_or_else(PoisonError::into_inner);
        loop {
            if let Some(result) = &*opened {
                return result.clone();
            }
            opened = self.opening.wait(opened).unwrap_or_else(PoisonError::into_inner);
        }
    }

    pub fn signal(&self) -> i64 {
        self.bell.as_raw_fd().into()
    }

    /// Gives the version of the tree. A closed window takes it and shows nothing.
    pub fn show(&self, root: Option<Node>, heard: i64) -> Result<i64, String> {
        let canvases = root.as_ref().map(Node::canvases);
        let mut state = self.state();
        if let Some(keys) = canvases {
            let before = state.shapes.len();
            state.shapes.retain(|key, _| keys.iter().any(|known| known == key));
            state.painted |= state.shapes.len() < before;
        }
        let version = state.picture.as_ref().map_or(1, |last| last.version + 1);
        let root = match (root, &state.picture) {
            (Some(root), _) => Arc::new(root),
            (None, Some(last)) => last.root.clone(),
            (None, None) => return Err("there is no last tree to show again".to_string()),
        };
        state.picture = Some(Picture { root, version, heard });
        state.fresh = true;
        wake(state);
        Ok(version)
    }

    pub fn paint(&self, pictures: Vec<Painted>) {
        let mut state = self.state();
        state.shapes.extend(pictures.into_iter().map(|picture| (picture.key, Arc::new(picture.shapes))));
        state.painted = true;
        wake(state);
    }

    pub fn quit(&self) {
        let mut state = self.state();
        state.quit = true;
        // The window may let go of its dialogs with no word.
        for dialog in state.asked.drain(..).filter_map(|dialog| dialog.upgrade()) {
            dialog.give(Err(CLOSED.to_string()));
        }
        wake(state);
    }

    pub fn ask(&self, question: Question) -> Result<Arc<Dialog>, String> {
        check(&question)?;
        let dialog = Arc::new(Dialog::new().map_err(|error| error.to_string())?);
        let mut state = self.state();
        if state.quit {
            return Err(CLOSED.to_string());
        }
        state.asked.retain(|dialog| dialog.strong_count() > 0);
        state.asked.push(Arc::downgrade(&dialog));
        state.questions.push_back((question, dialog.clone()));
        wake(state);
        Ok(dialog)
    }

    /// The next thing for the window to do. Of the trees that came together it gives the last one, after the shapes.
    pub async fn order(&self) -> Order {
        poll_fn(|cx| {
            let mut state = self.state();
            if state.quit {
                return Poll::Ready(Order::Quit);
            }
            if let Some((question, dialog)) = state.questions.pop_front() {
                return Poll::Ready(Order::Ask(question, dialog));
            }
            if state.painted {
                state.painted = false;
                return Poll::Ready(Order::Paint(state.shapes.clone()));
            }
            if state.fresh
                && let Some(picture) = state.picture.clone()
            {
                state.fresh = false;
                return Poll::Ready(Order::Show(picture));
            }
            state.waker = Some(cx.waker().clone());
            Poll::Pending
        })
        .await
    }

    pub fn press(&self, version: i64, number: i64) {
        self.tell(&mut self.state(), Said::Used(version, number, 0, 0));
    }

    /// Gives the number of the value.
    pub fn change(&self, version: i64, number: i64, value: i64) -> i64 {
        let mut state = self.state();
        state.serial += 1;
        let serial = state.serial;
        self.tell(&mut state, Said::Used(version, number, serial, value));
        serial
    }

    pub fn dropped(&self, paths: Vec<String>) {
        if !paths.is_empty() {
            self.tell(&mut self.state(), Said::Dropped(paths));
        }
    }

    pub fn close(&self) {
        let mut state = self.state();
        if state.closed.is_none() {
            state.closed = Some(Instant::now());
            self.tell(&mut state, Said::Closing);
        }
    }

    pub fn said(&self) -> Result<Said, String> {
        let mut state = self.state();
        if let Some(event) = state.events.pop_front() {
            if state.events.is_empty() {
                // The byte is there: `tell` put it when the first event came.
                let _ = (&self.bell).read(&mut [0]);
            }
            return Ok(event);
        }
        match state.closed {
            Some(at) if at.elapsed() >= GRACE => Err(CLOSED.to_string()),
            _ => Ok(Said::Nothing),
        }
    }

    fn tell(&self, state: &mut State, event: Said) {
        state.events.push_back(event);
        if state.events.len() == 1 {
            // Both ends live as long as `self`, and at most one byte waits: the write cannot fail.
            let _ = (&self.ringer).write(&[1]);
        }
    }

    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// Wakes the window with the lock released.
fn wake(mut state: MutexGuard<'_, State>) {
    let waker = state.waker.take();
    drop(state);
    if let Some(waker) = waker {
        waker.wake();
    }
}

#[cfg(test)]
mod tests {
    use std::io::ErrorKind;
    use std::pin::pin;
    use std::task::Context;

    use super::*;
    use crate::gpui_window_native::Line;
    use crate::tree::tree;

    fn spacer() -> Option<Node> {
        tree(vec![Line { kind: 3, flags: 0, fills: true, value: 0, children: 0, texts: vec![] }]).ok()
    }

    fn rings(link: &Link) -> bool {
        // Takes the byte and puts it back.
        match (&link.bell).read_exact(&mut [0]) {
            Ok(()) => (&link.ringer).write_all(&[1]).is_ok(),
            Err(error) => {
                assert_eq!(error.kind(), ErrorKind::WouldBlock);
                false
            }
        }
    }

    #[test]
    fn gives_each_tree_a_version_and_an_equal_one_keeps_its_widgets() {
        let link = Link::new().unwrap();
        assert!(link.show(None, 0).is_err());
        assert_eq!(link.show(spacer(), 0), Ok(1));
        let first = link.state().picture.clone().unwrap();
        assert_eq!(link.show(None, 4), Ok(2));
        let second = link.state().picture.clone().unwrap();
        assert!(Arc::ptr_eq(&first.root, &second.root));
        assert_eq!((second.version, second.heard), (2, 4));
    }

    #[test]
    fn the_shapes_of_the_next_tree_stay_and_those_of_a_canvas_that_left_go() {
        let link = Link::new().unwrap();
        let canvas = |key: &str| {
            let texts = vec![key.to_string(), String::new()];
            tree(vec![Line { kind: 16, flags: 0, fills: true, value: 0, children: 0, texts }]).ok()
        };
        let paint = |key: &str| link.paint(vec![Painted { key: key.to_string(), shapes: vec![] }]);
        let keys = || {
            let mut keys: Vec<_> = link.state().shapes.keys().cloned().collect();
            keys.sort();
            keys
        };
        let next = || pin!(link.order()).poll(&mut Context::from_waker(Waker::noop()));

        paint("a");
        link.show(canvas("a"), 0).unwrap();
        paint("b");
        // The window is late: the shapes of both come before a tree.
        assert!(matches!(next(), Poll::Ready(Order::Paint(shapes)) if shapes.len() == 2));
        assert!(matches!(next(), Poll::Ready(Order::Show(_))));
        assert!(next().is_pending());
        link.show(canvas("b"), 0).unwrap();
        assert_eq!(keys(), ["b"]);
        link.show(None, 0).unwrap();
        assert_eq!(keys(), ["b"]);
        // The window lets go of those of "a" too, and has nothing more to paint after that.
        assert!(matches!(next(), Poll::Ready(Order::Paint(shapes)) if shapes.keys().eq(["b"])));
        assert!(matches!(next(), Poll::Ready(Order::Show(_))));
        assert!(next().is_pending());
        link.show(spacer(), 0).unwrap();
        assert!(matches!(next(), Poll::Ready(Order::Paint(shapes)) if shapes.is_empty()));
    }

    #[test]
    fn rings_while_events_wait_and_numbers_only_the_values() {
        let link = Link::new().unwrap();
        assert!(!rings(&link));
        assert_eq!(link.change(1, 7, 500), 1);
        link.press(1, 2);
        assert_eq!(link.change(2, 7, 510), 2);
        let said: Vec<_> = (0..3).map(|_| (rings(&link), link.said().unwrap())).collect();
        let expected = [Said::Used(1, 7, 1, 500), Said::Used(1, 2, 0, 0), Said::Used(2, 7, 2, 510)];
        assert_eq!(said, expected.map(|event| (true, event)));
        assert!(!rings(&link));
        assert_eq!(link.said(), Ok(Said::Nothing));
    }

    #[test]
    fn a_closed_window_says_so_once_and_then_fails() {
        let link = Link::new().unwrap();
        link.close();
        link.close();
        assert!(rings(&link));
        assert_eq!(link.said(), Ok(Said::Closing));
        assert_eq!(link.said(), Ok(Said::Nothing));
        link.state().closed = Instant::now().checked_sub(GRACE);
        assert_eq!(link.said(), Err("the window is closed".to_string()));
        assert_eq!(link.show(spacer(), 0), Ok(1));
    }
}
