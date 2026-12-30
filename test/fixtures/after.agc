## What a program does after its window, for test/test_after.py: it always prints "after", waits for the end of its input
## and ends with the status 3. The window is red.
##
## - `quit`: the app ends by itself. Its window stays until the program ends.
## - `task`: the same, in a task that ends, which closes the window. A number after it says how many times 50 ms it takes.
## - `dialog`: the same as `task`, and a dialog of the system is open then.
## - `wait`: the app ends when its window is closed.
## - `cancel`: the task is cancelled while it opens the window.
## - `size`: the window cannot open.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node, Shape} from "pkg/ui/ui"

LOOP_MS = 10_000

def main() -> Void
  mode = System.args()[0]
  case mode
    "quit" -> show(mode, 400)
    "task" -> Task.await(Task.spawn(-> { show(mode, 400) }))
    "dialog" -> Task.await(Task.spawn(-> { show(mode, 400) }))
    "wait" -> show(mode, 400)
    "cancel" -> cancel()
    _ -> show(mode, 0)
  end

  if mode != "quit"
    puts("the loop #{loop_state()}")
  end

  puts("after")
  IO.read()
  System.exit(3)
end

private

extern module "gpui_window"
  main def run_loop() -> Void
end

# With no window to open `run_loop` returns at once, but only when the first one, with the loop, has returned.
def loop_state() -> String
  case Task.await(Task.spawn(&run_loop), LOOP_MS)
    Await.Done(_) -> "ended"
    Await.TimedOut -> "still runs"
  end
end

def show(mode: String, width: Int) -> Void
  case Gpui.open("After", width: width, height: 300)
    ok(window) -> puts(Ui.run(window.screen, app(window, mode)))
    error(e) -> puts("no window: #{e.message}")
  end
end

def app(window: Gpui.Window, mode: String) -> Ui.App[Int, Int, Gpui.Event]
  Ui.App(
    model: 0,
    update: ->(count: Int, msg: Int) { update(window, mode, count + msg) },
    view: ->(_count: Int) { Node.Col([Ui.text("After"), Ui.canvas("red", "A red page")]) },
    paint: some(->(_count: Int, _key: String) { [Shape.Rect(0.0, 0.0, 1.0, 1.0, 0.0, 0xFFFF0000)] }),
    subscriptions: some(->(_count: Int) { ticks(mode) }),
  )
end

def update(window: Gpui.Window, mode: String, count: Int) -> Ui.Step[Int, Int]
  return Ui.Step(model: count, cmds: [Ui.Cmd.Quit]) if count == last()
  return Ui.Step(model: count, cmds: [Ui.Cmd.Run(-> { choose(window) })]) if mode == "dialog" and count == 1

  Ui.Step(model: count)
end

def last() -> Int
  args = System.args()
  return 20 if args.size < 2

  args[1].to_i.unwrap!
end

def choose(window: Gpui.Window) -> Int
  _ = Gpui.choose_files(window)
  0
end

def ticks(mode: String) -> List[Ui.Sub[Int, Gpui.Event]]
  return [] if mode == "wait"

  [Ui.Sub.Tick(50, 1)]
end

def cancel() -> Void
  opening = Task.spawn(-> { show("cancel", 400) })
  Task.sleep(5)
  Task.cancel(opening)
end
