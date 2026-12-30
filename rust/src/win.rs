//! What GPUI does not do on Windows.

const PER_MONITOR_AWARE_V2: isize = -4;

#[link(name = "user32")]
unsafe extern "system" {
    fn SetThreadDpiAwarenessContext(context: isize) -> isize;
}

/// The windows of this thread draw in the pixels of their screen. GPUI expects it from the manifest of the program,
/// and that of `agentica.exe` does not ask for it: Windows would draw them at 96 dpi and stretch them.
pub fn draw_in_real_pixels() {
    // SAFETY: the context is one of the constants of Windows. A version that does not know it changes nothing.
    unsafe { SetThreadDpiAwarenessContext(PER_MONITOR_AWARE_V2) };
}
