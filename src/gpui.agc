## A native window for the apps of `ui`, drawn with GPUI.

import Ui from "pkg/ui/ui"
import Wire from "pkg/ui/wire"

## Opens a window and gives the screen for `Ui.run`. The window closes when the task that opened it ends.
## Open it before work that reads the environment, as GPUI takes two variables out of it at its start.
##
## When the user closes it the app gets `Event.Back`, which ends an app that has no `back`. An app that goes on gets an
## error a second later, as its screen is gone.
def open(title: String, width: Int = 480, height: Int = 640) -> Result[Ui.Screen[Int]]
  window = try open_window(title, width, height)
  signal = signal(window)
  ok(
    Ui.Screen(
      draw: ->(lines: List[Wire.Line], same: Bool, heard: Int) { draw(window, lines, same, heard) },
      next_event: ->(ms: Int) { next_event(window, signal, ms) },
    ),
  )
end

private

enum Said
  Nothing
  Closing
  Used(Int, Int, Int, Int)
end

extern module "gpui_window"
  resource Window
  compute def open_window(title: String, width: Int, height: Int) -> Result[Window]
  ## The descriptor that can be read while `said` has something to give.
  def signal(window: Window) -> Int
  ## Shows the tree, or the last one again when `lines` is none, and gives its version.
  def show(window: Window, lines: Optional[List[Wire.Line]], heard: Int) -> Result[Int]
  def said(window: Window) -> Result[Said]
end

def draw(window: Window, lines: List[Wire.Line], same: Bool, heard: Int) -> Result[Int]
  return show(window, none, heard) if same

  show(window, some(lines), heard)
end

def next_event(window: Window, signal: Int, ms: Int) -> Result[Optional[Ui.Event[Int]]]
  found = try event_of(said(window))
  return ok(found) if found.some? or ms <= 0

  case Native.wait_readable(signal, ms)
    ok(_) -> event_of(said(window))
    error(e) if e.is_a?("native.timeout") -> ok(none)
    error(e) -> error(e)
  end
end

def event_of(got: Result[Said]) -> Result[Optional[Ui.Event[Int]]]
  case try got
    Said.Nothing -> ok(none)
    Said.Closing -> ok(some(Ui.Event.Back))
    Said.Used(version, number, serial, value) -> ok(some(Ui.Event.Widget(version, number, serial, value, "")))
  end
end
