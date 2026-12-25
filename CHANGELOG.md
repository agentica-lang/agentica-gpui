# Changelog

## [Unreleased]

- `Gpui.open` opens a native window on Linux and shows an app of `ui` in it.
- `Gpui.open` gives a `Gpui.Window`, and its `screen` is for `Ui.run`. Files dropped on it come as an event, and `Gpui.choose_files`, `choose_folder` and `choose_save` open the dialogs of the system.
- Pictures: `Ui.image` and `Ui.icon_button` of `ui`, from PNG, JPEG, WebP, GIF and SVG files; an SVG may have only plain shapes. The next picture of an animation does not draw the tree again.
- A column of buttons inside a `Scroll` is a flat list, which draws only the rows that show.
- A `Scroll` inside a `Box` stays inside it.
- `examples/player`, a very small music player, with an animation and its tracks at the right. It opens a folder or one file, and plays with the package `audio`.
