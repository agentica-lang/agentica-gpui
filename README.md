# agentica-gpui

Native windows for [Agentica](https://github.com/agentica-lang/agentica) apps, on Linux, on macOS (see [macOS](#macos)) and on Windows (see [Windows](#windows)). An app is written with [`ui`](https://www.agentica-lang.com/packages/ui/) (a model, an `update` and a `view`), and this package shows it in a window drawn with [GPUI](https://github.com/zed-industries/gpui).

![The music player of examples/player, dark](docs/player.png)

## Example

`examples/counter.agc`:

```ruby
import Gpui from "../src/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"

enum Msg
  Add
  Clear
end

def update(count: Int, msg: Msg) -> Ui.Step[Int, Msg]
  case msg
    Msg.Add -> Ui.Step(model: count + 1)
    Msg.Clear -> Ui.Step(model: 0)
  end
end

def view(count: Int) -> Node[Msg]
  Node.Box(
    Node.Col([
      Ui.text("#{count} taps", Ui.Look.Title),
      Node.Row([
        Ui.button("Add one", Msg.Add),
        Ui.button("Clear", Msg.Clear, tone: Ui.Tone.Quiet, enabled: count > 0),
      ]),
    ]),
  )
end

def main() -> Void
  app: Ui.App[Int, Msg, Gpui.Event] = Ui.App(model: 0, update: &update, view: &view)
  case Gpui.open("Counter", width: 320, height: 160)
    ok(window) -> puts(Ui.run(window.screen, app))
    error(e) -> IO.warn(e.message)
  end
end
```

```sh
make build
agentica examples/counter.agc
```

After three presses, closing the window prints `ok(3)`.

`Gpui.open(title, width = 480, height = 640)` opens the window and gives a `Gpui.Window`, whose `screen` is for `Ui.run`. The window closes when the task that opened it ends. When the user closes it, the app gets `Ui.Event.Back`, which ends an app that has no `back`; an app that goes on gets an error a second later.

A column with nothing but buttons inside a `Scroll` is drawn as a flat list to pick from, with its strong button as the picked row. A row that starts with a button and goes on with texts and icon buttons is one too, and a text makes it grey. It takes only the first of some quick presses at one place, such as a double click (0.4 s on Linux), so that the second one does not meet the next row. With any other widget in the column they are common widgets, and the list goes back to its top when it changes from one to the other. A strong icon button is larger than a quiet one, and a row of only icon buttons is drawn close together.

Files and folders dropped on the window come as `Gpui.Event.Dropped(paths)`, with their full paths (with `/` on Windows too), to an app that asks for them:

```agentica
subscriptions: some(->(_model: Model) { [Ui.Sub.Events(->(event: Gpui.Event) { Msg.Platform(event) })] })
```

The dialogs of the system wait for the user, so call them in a `Ui.Cmd.Run`. On Linux they need xdg-desktop-portal, and without it they give an error:

| Function | Gives |
|---|---|
| `Gpui.choose_files(window)` | the paths, none of them when the user cancels |
| `Gpui.choose_folder(window)` | the path, or `none` |
| `Gpui.choose_save(window, folder, name)` | the path, or `none`; it starts in `folder` with that name, and writes nothing |

A path that is not UTF-8 is an error of a dialog and is left out of a drop. On X11 a very large drop, of some thousands of files, may not come: drop their folder.

What the dialogs cannot say:

- A dialog that fails after it opened, or files that have no path on this machine, look like a cancel.
- When the program of the dialog dies, the call waits until the window closes.
- A task that is cancelled leaves its dialog on the screen, until the window closes on macOS and Windows.
- In a dialog, and in a drop on Wayland, GPUI takes the path of an address of any kind: `trash:///a.mp3` comes as `/a.mp3`. On X11 only files come.

It shows PNG, JPEG, WebP, GIF and SVG files, and an animated WebP or GIF moves. A file is read once while it stays in the tree. All the pictures of an animation are in memory at once, 4 bytes a pixel. The orientation that the EXIF data of a WebP gives is not applied. These are not shown:

- One that needs more than 256 MB, has a side over 8,192 pixels, or has more than 2,000 pictures. While it is read it may take some times more.
- An SVG that is compressed, larger than 1 MB, or that has anything but plain shapes: an image, `use`, text, a filter, a pattern, a marker, a mask, a clip path, an `<!ENTITY`, or elements over 100 deep. It is drawn at twice its size, so its sides have half the limit, and one with very many shapes for its size, or with see-through parts on a very large sheet, is refused too. An icon is an SVG of 64 KB at most.

A `Ui.canvas` shows what `App.paint` gives for it. A frame of `Ui.Sub.Frames` paints only the canvases, over the tree as it was drawn last, so it costs the same beside a list of 10,000 rows. A picture at rest is not painted again until something else in the window changes. The sides of a polygon that cross leave holes. The colors are the ones of the app, also when the theme changes.

It follows the light or dark theme of the system. A tree may be 200 nested widgets deep; a deeper one is an error.

## The player

`examples/player` plays MP3, FLAC and WAV files with the package [`audio`](https://www.agentica-lang.com/packages/audio/). With no sound output it opens, and says so when a track plays:

```sh
make build
cd examples/player
agentica player.agc [PATH]
```

or, from the root, `make player` (with `make player ARGS=[PATH]`), which builds the library too.

`PATH` is a folder, a file, which plays with the rest of its own folder after it, or an `.m3u8` list. With no path it opens empty.

- The buttons above the list open files or a list, open a folder, save the list and clear it. What is opened takes the place of the list and plays. The x of a row takes it off the list, never off the disk.
- Files, folders and lists dropped on the window go to the end of the list.
- A folder gives its files in order of name, and then those of the folders in it, one after the other. Names that start with a dot and links to folders are left out, and the player says when a folder cannot be read. The list holds 10,000 tracks, and the player says when it was cut.
- A saved list is an `.m3u8` in UTF-8, with a path on each line, relative for the files under its folder. A list of another program may be up to 16 MiB; addresses of the network, other lists and, except on Windows, Windows drives in it are left out, and the player says how many. To save over such a list loses them, and its titles and comments.
- The gear beside the volume opens the options above the list, and closes them, as their last button does. They are for the picture (the 3D animation, or bars, rings or a wave that follow the sound), for the repeat (off, all or one) and for the shuffle. The next run starts without them.
- A shuffle plays each track once, from the one that plays now, and then stops, or starts the same order again with "All". A song that is picked in the list comes right after the one that played, and a track that comes later goes to the end.
- A picture of the sound moves some 30 times a second. When the sound stops it comes to rest, and then costs nothing.
- A file that is gone stays in the list as "missing" and is passed over.

`examples/player/art/ribbons.py` makes its animation with Blender 4.3, on the CPU in some 12 minutes:

```sh
cd examples/player/art
blender -b --factory-startup -P ribbons.py -- /tmp/ribbons
ffmpeg -framerate 24 -i /tmp/ribbons/%03d.png -c:v libwebp_anim -quality 82 -compression_level 6 -loop 0 ribbons.webp
```

## Build

Needs Agentica 0.50.0 or later, Rust (rustup takes the version of `rust-toolchain.toml`; its `cargo` comes before any other in `PATH`), a C compiler, on Windows what [its section](#windows) says and, on Debian or Ubuntu:

```sh
sudo apt install pkg-config libfontconfig-dev libwayland-dev libxkbcommon-dev libxkbcommon-x11-dev
```

`make build` puts the native library, about 29 MB, in `native/` (`libgpui_window.so` on Linux, `libgpui_window.dylib` on macOS, `gpui_window.dll` on Windows). The first build takes some ten minutes. A window needs Wayland or X11, and Vulkan, or OpenGL with `libEGL.so.1`, on Linux; on macOS and Windows it needs the desktop session of a user.

For a window that stays empty, `GPUI_LOG=FILE agentica app.agc` writes to the file the errors of GPUI and, on Linux and Windows, which graphics device it took.

`make test` runs all the tests. The ones with windows use a virtual display on Linux and need `python3`, `xvfb`, `xauth`, `libxtst6` and `mesa-vulkan-drivers`. On macOS and Windows they open and close windows on the screen for some seconds, on Windows they also move the mouse and press keys, and the ones that need X11 do not run.

## macOS

The window runs on the main thread of the process, which Agentica gives it. So:

- A program opens one window. After it, and after an open that failed or was cancelled, `Gpui.open` gives an error.
- While the window is open, every other `main def` of the program waits, and so does the free of what one made ([#11](https://github.com/agentica-lang/agentica-gpui/issues/11)).
- When the system wants the app to quit, from the Dock or at a logout, the app gets `Ui.Event.Back` and its window closes. The program ends by itself, so that logout is cancelled.
- When the program goes on for long after its window, it does not answer the system: a logout then waits for it, or asks the user to force it to quit.
- Nobody has tried to end the window while it fills the screen, in a space of its own.

The CI builds and tests it on macOS 15 with Intel and on macOS 26 with Apple silicon, with real windows: one that the user closes, one that quits as from the Dock, one whose task ends, one with a dialog open, one with a dialog that was just asked for, and a tree of 200 nested widgets. The first five tests ask that the window leaves the screen and that the program goes on, with its own exit status. macOS 26 with Intel is not tested: on the machine of the CI the icon service of macOS does not answer, and AppKit waits for it when the window opens. An earlier version ran the player on a Mac with Intel, with its dialogs and with sound. Nobody has tried this version by hand, and drops, the answer of a dialog, the mouse and the theme have no test on macOS.

## Windows

It builds with the Rust toolchain for MSVC, the default of rustup on Windows, and the Build Tools of Visual Studio with a Windows SDK, whose `fxc.exe` compiles the shaders of GPUI. `make` needs a POSIX shell in `PATH`, such as the one of Git for Windows. Without `make`, run what `make build` does:

```sh
agentica install
agentica deps/native-gen/cli.agc build src/gpui.agc
```

The library needs no Visual C++ redistributable. It draws with Direct3D 11.

- The window draws in the real pixels of a scaled screen, and follows it from one screen to another. With Agentica 0.53.0 or later, `agentica.exe` and a program built with it declare per-monitor DPI awareness, so Windows does not stretch the dialogs of the system either (nobody has seen them on a scaled screen); with an older Agentica it may.
- When the user logs off or shuts Windows down with a window open, GPUI ends the program with the status 0, and what comes after the window does not run.
- A panic inside GPUI mostly ends the program, and does not come as an error.

The CI builds and tests it on Windows Server 2025 (x86-64), with a screen that is not scaled and with Direct3D in software: the window that the user closes, the one whose task ends, one with a dialog open, a tree of 200 nested widgets, clicks, Alt+F4, a file chosen in the dialog, a dialog that is cancelled, one that opens while another program is in front, and the player with a folder, on a machine with no sound. Nobody has tried it by hand, on Windows 10 or 11, on a scaled screen or with sound, and drops and the dialogs for a folder and for saving have no test on Windows.

## Use it in an app

In the folder of the app, which has an `agentica.toml`:

```sh
agentica add ui https://github.com/agentica-lang/packages --tag ui-0.3.0 --subdir ui
agentica add gpui https://github.com/agentica-lang/agentica-gpui --tag 0.1.0
```

Then `import Gpui from "pkg/gpui/gpui"`. `agentica install` downloads the native library of the system, some 12 MB, and checks its SHA-256; it needs no Rust.

| System | Library | Tested by the CI on |
|---|---|---|
| Linux, x86-64 | in the release; needs glibc 2.35 or later | Ubuntu 26.04, and Ubuntu 22.04 on a display with no transparent windows; both with no graphics card |
| macOS, Apple silicon | in the release | macOS 26 |
| Windows, x86-64 | in the release | Windows Server 2025 |
| macOS, Intel | [from the source](#from-the-source) | macOS 15 |
| Linux, arm64 | the one of the release does not open there | |

On Linux the desktop has the other libraries that it needs. On a small system: `sudo apt install libfontconfig1 libwayland-client0 libxkbcommon-x11-0`, a font with latin letters, and a driver: `mesa-vulkan-drivers`, or OpenGL with `libegl1`.

On X11 with no graphics card, the window stays empty on a normal display of Ubuntu 22.04: the software driver of Mesa before 24.0 cannot draw in it. Debian 12 has such a Mesa too. A graphics card on these systems is not tested.

The libraries are not signed by a known developer. macOS and Windows ask about files that a browser downloaded, and `agentica install` does not mark its files as such, so no question is expected. Smart App Control of Windows 11, where it is on, may refuse the library. After a download with a browser, macOS refuses it until `xattr -d com.apple.quarantine FILE`.

### From the source

Clone this repository beside the app, run `make build` in it (see [Build](#build)), in `main` or in the tag `native-X.Y.Z` of a release, which has the same sources as `X.Y.Z`, and name it by its path:

```toml
[dependencies]
gpui = { path = "../agentica-gpui" }
ui = { git = "https://github.com/agentica-lang/packages", tag = "ui-0.3.0", subdir = "ui" }
```

## Missing

- A drop on X11 from a program that is slower to give the list of files than the user is to let go: with GPUI 0.3.0 the files come at the next click, and the drop after it is lost.
- Drops on Wayland are not tested. One that ends before the list was read is lost.
- Text fields and web pages: the window shows a line that says so.
- The keyboard: only the mouse uses the widgets.
- A scroll bar: a list scrolls with the wheel or the touchpad.
- Many windows one after another in one program: GPUI 0.3.0 keeps some idle threads of each until the program ends.

## License

Apache-2.0. [THIRD_PARTY.md](THIRD_PARTY.md) lists the code of others.
