## A native window for the apps of `ui`, drawn with GPUI.

import Ui from "pkg/ui/ui"
import Wire from "pkg/ui/wire"

## `screen` is for `Ui.run`, and the window itself for the dialogs.
struct Window
  screen: Ui.Screen[Event]
  handle: Handle
end

## What `Ui.Event.Own` and `Ui.Sub.Events` carry.
enum Event
  ## The full paths of the files and folders that the user dropped on the window, with `/` on Windows too.
  Dropped(List[String])
end

## Opens a window. The window closes when the task that opened it ends.
## Open it before work that reads the environment, as GPUI takes two variables out of it at its start.
##
## When the user closes it the app gets `Event.Back`, which ends an app that has no `back`. An app that goes on gets an
## error a second later, as its screen is gone.
##
## On macOS a program opens one window: after that, and after an open that failed or was cancelled, this gives an error.
def open(title: String, width: Int = 480, height: Int = 640) -> Result[Window]
  window = try open_window(title, width, height)
  if System.os() == "macos"
    _ = Task.spawn(&run_loop)
  end

  case answer(opening(window))
    ok(_) -> opened(window)
    error(e) ->
      Native.close(window)
      error(e)
  end
end

## The dialog of the system to choose files. It waits for the user, so an app calls it in a `Ui.Cmd.Run`. Empty when the
## user cancels it.
def choose_files(window: Window) -> Result[List[String]] = ask_user(window, Question.Files)

## The dialog to choose one folder. None when the user cancels it.
def choose_folder(window: Window) -> Result[Optional[String]] = one(ask_user(window, Question.Folder))

## The dialog to choose where to save a file, which starts in `folder` with the name `name`. It writes nothing. None when
## the user cancels it.
def choose_save(window: Window, folder: String, name: String) -> Result[Optional[String]]
  one(ask_user(window, Question.Save(folder, name)))
end

private

ANSWER_MS = 60_000

enum Said
  Nothing
  Closing
  Used(Int, Int, Int, Int)
  Dropped(List[String])
end

enum Question
  Files
  Folder
  Save(String, String)
end

extern module "gpui_window"
  resource Handle
  resource Dialog
  compute def open_window(title: String, width: Int, height: Int) -> Result[Handle]
  ## Runs the loop of the window on the first thread of the process, which macOS needs. Elsewhere it has a thread of
  ## its own.
  main def run_loop() -> Void
  ## Its answer comes once the window is open: no path, or why there is no window.
  def opening(window: Handle) -> Dialog
  ## The descriptor that can be read while `said` has something to give.
  def signal(window: Handle) -> Int
  ## Shows the tree, or the last one again when `lines` is none, and gives its version.
  def show(window: Handle, lines: Optional[List[Wire.Line]], heard: Int) -> Result[Int]
  ## Shows the shapes of these canvases, and the others stay as they are.
  def paint(window: Handle, pictures: List[Wire.Picture]) -> Void
  def said(window: Handle) -> Result[Said]
  compute def ask(window: Handle, question: Question) -> Result[Dialog]
  ## The descriptor that can be read once `answered` has the answer.
  def answer_signal(dialog: Dialog) -> Int
  def answered(dialog: Dialog) -> Result[List[String]]
end

def opened(window: Handle) -> Result[Window]
  signal = signal(window)
  screen: Ui.Screen[Event] = Ui.Screen(
    draw: ->(lines: List[Wire.Line], same: Bool, heard: Int) { draw(window, lines, same, heard) },
    next_event: ->(ms: Int) { next_event(window, signal, ms) },
    paint: some(->(pictures: List[Wire.Picture]) { painted(window, pictures) }),
  )

  ok(Window(screen: screen, handle: window))
end

def draw(window: Handle, lines: List[Wire.Line], same: Bool, heard: Int) -> Result[Int]
  return show(window, none, heard) if same

  show(window, some(lines), heard)
end

def painted(window: Handle, pictures: List[Wire.Picture]) -> Result[Void]
  paint(window, pictures)
  ok()
end

def next_event(window: Handle, signal: Int, ms: Int) -> Result[Optional[Ui.Event[Event]]]
  found = try event_of(said(window))
  return ok(found) if found.some? or ms <= 0

  case Native.wait_readable(signal, ms)
    ok(_) -> event_of(said(window))
    error(e) if e.is_a?("native.timeout") -> ok(none)
    error(e) -> error(e)
  end
end

def ask_user(window: Window, question: Question) -> Result[List[String]] = answer(try ask(window.handle, question))

def answer(dialog: Dialog) -> Result[List[String]]
  signal = answer_signal(dialog)
  while true
    case Native.wait_readable(signal, ANSWER_MS)
      ok(_) -> break
      error(e) if e.is_a?("native.timeout") -> next
      error(e) -> return error(e)
    end
  end

  answered(dialog)
end

def one(answer: Result[List[String]]) -> Result[Optional[String]]
  paths = try answer
  return ok(none) if paths.empty?

  ok(some(paths[0]))
end

def event_of(got: Result[Said]) -> Result[Optional[Ui.Event[Event]]]
  case try got
    Said.Nothing -> ok(none)
    Said.Closing -> ok(some(Ui.Event.Back))
    Said.Used(version, number, serial, value) -> ok(some(Ui.Event.Widget(version, number, serial, value, "")))
    Said.Dropped(paths) -> ok(some(Ui.Event.Own(Event.Dropped(paths))))
  end
end
