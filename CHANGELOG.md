# Changelog

## [Unreleased]

- On macOS, a window opened from the terminal requests focus when it appears.
- On macOS, GPUI uses Apple's text system to draw labels, track names and settings.

- macOS on Intel (x86_64) is supported: the window's loop runs on the main thread with a `main def`, `make build` writes `libgpui_window.dylib`, and `make player` runs the player. Needs Agentica 0.50.0.
- `Gpui.open` opens a native window on Linux and gives a `Gpui.Window`, whose `screen` shows an app of `ui` with `Ui.run`.
- Files dropped on the window come as an event, and `Gpui.choose_files`, `choose_folder` and `choose_save` open the dialogs of the system.
- Pictures: `Ui.image` and `Ui.icon_button` of `ui`, from PNG, JPEG, WebP, GIF and SVG files; an SVG may have only plain shapes. The next picture of an animation does not draw the tree again.
- Canvases: `Ui.canvas` of `ui`, with its rectangles, circles, lines and polygons. A frame of `Sub.Frames` does not draw the tree again.
- A column of buttons inside a `Scroll` is a flat list, which draws only the rows that show. A row may have texts and icon buttons after its button.
- A `Scroll` inside a `Box` stays inside it.
- `examples/player`, a very small music player, with an animation and its tracks at the right. It opens and takes dropped files, folders with the folders in them, and `.m3u8` lists, saves its list, and plays with the package `audio`. Its options have three pictures that follow the sound, repeat and shuffle.
