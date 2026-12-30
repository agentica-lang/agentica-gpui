# agentica-gpui

A native window for the apps of [`ui`](https://www.agentica-lang.com/packages/ui/), drawn with GPUI, on Linux, macOS and Windows.

## Map

```text
src/gpui.agc             the whole API: the window, its drops and the dialogs, and the `extern module` block of the bridge
rust/src/thread.rs       the only place that enters GPUI's loop: it opens the window and ends the loop
rust/src/mac.rs          macOS only: ends the loop and leaves the process alive, also when the system wants the app to quit
rust/src/bell.rs         the two joined sockets that a task waits on
rust/src/win.rs          Windows only: draws in the real pixels of a scaled screen
rust/src/link.rs         what the tasks and the window share: the last tree, the events, the descriptor to wait on
rust/src/tree.rs         the lines of `pkg/ui/wire` to a tree; `place` names a widget from one tree to the next
rust/src/view.rs         draws a tree, turns the mouse into events and keeps the values not answered yet
rust/src/image.rs        loads the pictures and paints them over the tree, so that an animation does not draw it again
rust/src/canvas.rs       paints the shapes of the canvases over the tree, in the same way
rust/src/svg.rs          which SVG files are safe to draw
rust/src/files.rs        files dropped on the window, and the dialogs of the system
rust/src/x11.rs          Linux only: the list of a drop, which GPUI cuts
rust/src/theme.rs        the colors, light and dark
rust/src/gpui_window_native.rs   made by native-gen from src/gpui.agc
examples/counter.agc     the example of the README
examples/player/         the music player: model.agc, turns.agc (which track is next), picture.agc (the pictures that follow the sound) and playlist.agc are pure, disk.agc reads and writes files, playback.agc has the sound (package `audio`), art/ its pictures
test/test_after.py       what a program does after its window, on each system; on macOS (test/mac.py) and Windows (test/windows.py) also the screen, the
                         close button and a dialog, and on macOS the Dock
test/test_windows.py     Windows only: clicks, keys, the file dialog and the player
test/test_window.py      real windows on a virtual display; test/display.py is its mouse and camera, test/portal.py its file dialogs
```

## Commands

- `make build` builds the native library into `native/` (needs Rust; `rust-toolchain.toml` has the version).
- `make check` (format, generated files, types, clippy), `make unit`, `make window`, and `make test` for all.
- After a change of an `extern module` block, `make build`.

## Rules

- On Linux, start a program with a window through `test/hidden.sh` only: no desktop, no GPU, no speakers.
- The contract is the page [Screens](https://www.agentica-lang.com/packages/ui/screen/) of `ui`: kinds, flags,
  versions, `serial` and `heard`. A change of it goes to `ui` first.
- No app logic in Rust. `unsafe` stays in `agentica-native`, the generated file, `mac.rs` and `win.rs`.
- macOS needs GPUI's loop on the main thread of the process: only `thread.rs` knows where the loop runs. Never call
  `App::quit` there, which ends the process.
- GPUI breaks its API between releases: its version is exact.
- A change that a user sees adds a line under `## [Unreleased]` of `CHANGELOG.md`.
