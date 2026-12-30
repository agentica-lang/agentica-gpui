//! `GPUI_LOG=FILE` writes what GPUI says to the file: the graphics device that it took, and what went wrong while it drew.

use std::fs::File;
use std::io::Write;
use std::sync::OnceLock;

use log::{LevelFilter, Log, Metadata, Record};

static FILE: OnceLock<File> = OnceLock::new();

struct Lines;

impl Log for Lines {
    fn enabled(&self, _: &Metadata<'_>) -> bool {
        true
    }

    fn log(&self, record: &Record<'_>) {
        if let Some(mut file) = FILE.get() {
            let _ = file.write_all(format!("{} {}: {}\n", record.level(), record.target(), record.args()).as_bytes());
        }
    }

    fn flush(&self) {}
}

pub fn start() {
    let Some(path) = std::env::var_os("GPUI_LOG") else { return };
    if FILE.get().is_none()
        && let Ok(file) = File::create(path)
        && FILE.set(file).is_ok()
        && log::set_logger(&Lines).is_ok()
    {
        log::set_max_level(LevelFilter::Info);
    }
}
