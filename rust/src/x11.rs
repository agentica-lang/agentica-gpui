//! The list of a drop on X11.
//!
//! GPUI 0.3.0 reads only the first 4 KB of the list, and cuts a path in two. The list is still a property of the
//! window, so the source is not asked again. When it cannot be read there is no drop: GPUI's may have a wrong path.

use std::path::PathBuf;

use gpui::Window;
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use url::Url;
use x11rb::protocol::xproto::{AtomEnum, ConnectionExt};

/// In units of 4 bytes.
const LARGEST_LIST: u32 = 4 << 20;

/// None when the window is not of X11.
pub fn dropped(window: &Window) -> Option<Vec<PathBuf>> {
    let list = take_list(x11_window(window)?).unwrap_or_default();
    Some(list.split(|byte| *byte == b'\n').filter_map(file).collect())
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
