# Changelog

## [Unreleased]

## [0.1.0] - 2026-12-30

The first release.

- `agentica install` downloads the native library for Linux (x86-64, glibc 2.35 or later), macOS with Apple silicon and Windows (x86-64), so an app needs no Rust. On macOS with Intel the package builds from the source.
- `GPUI_LOG=FILE` writes to a file the errors of GPUI and, on Linux and Windows, which graphics device it took.
- `Gpui.open` works on Windows (x86-64) too, tested on Windows Server 2025. The paths of drops and dialogs have `/` there. The player reads lists with Windows drives, servers and `\` on Windows.
- `Gpui.open` works on macOS too, tested on macOS 15 with Intel and on macOS 26 with Apple silicon: one window in a program, which goes on after it. It needs Agentica 0.50.0. `make player` runs the player.
- `Gpui.open` opens a native window on Linux and gives a `Gpui.Window`, whose `screen` shows an app of `ui` with `Ui.run`.
- Files dropped on the window come as an event, and `Gpui.choose_files`, `choose_folder` and `choose_save` open the dialogs of the system.
- Pictures: `Ui.image` and `Ui.icon_button` of `ui`, from PNG, JPEG, WebP, GIF and SVG files; an SVG may have only plain shapes. The next picture of an animation does not draw the tree again.
- Canvases: `Ui.canvas` of `ui`, with its rectangles, circles, lines and polygons. A frame of `Sub.Frames` does not draw the tree again.
- A column of buttons inside a `Scroll` is a flat list, which draws only the rows that show. A row may have texts and icon buttons after its button.
- A `Scroll` inside a `Box` stays inside it.
- `examples/player`, a very small music player, with an animation and its tracks at the right. It opens and takes dropped files, folders with the folders in them, and `.m3u8` lists, saves its list, and plays with the package `audio`. Its options have three pictures that follow the sound, repeat and shuffle.
