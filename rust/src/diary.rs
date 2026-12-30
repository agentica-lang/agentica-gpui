//! `GPUI_LOG=FILE` writes what GPUI says to the file: its errors and, on Linux and Windows, the graphics device that it took.

use std::fs::File;
use std::io::Write;
use std::path::Path;
use std::sync::Once;

use log::{LevelFilter, Log, Metadata, Record};

struct Lines(File);

impl Log for Lines {
    fn enabled(&self, _: &Metadata<'_>) -> bool {
        true
    }

    fn log(&self, record: &Record<'_>) {
        let line = format!("{} {}: {}\n", record.level(), record.target(), record.args());
        let _ = (&self.0).write_all(line.as_bytes());
    }

    fn flush(&self) {}
}

/// Once in a program, so that a second window does not empty the file.
pub fn start() {
    static STARTED: Once = Once::new();
    STARTED.call_once(|| {
        let Some(path) = std::env::var_os("GPUI_LOG") else { return };
        match File::create(&path) {
            Ok(file) => {
                if log::set_logger(Box::leak(Box::new(Lines(file)))).is_ok() {
                    log::set_max_level(LevelFilter::Info);
                }
            }
            Err(error) => eprintln!("GPUI_LOG: cannot write {}: {error}", Path::new(&path).display()),
        }
    });
}
