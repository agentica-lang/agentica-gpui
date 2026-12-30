## What a program does after its window, for test/test_after.py: it always prints "after", waits for the end of its input
## and ends with the status 3. The window is red.
##
## - `quit`: the app ends by itself after a line, or the end, of its input. Its window stays until the program ends.
## - `task`: the same, in a task that ends, which closes the window.
## - `dialog`: the same as `task`, and a dialog of the system is open then.
## - `late`: the same as `task`, but the dialog comes after a first line, and the end after a second one.
## - `asked`: the same as `task`, and a dialog was asked for just before.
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
    "asked" -> Task.await(Task.spawn(-> { show(mode, 400) }))
    "late" -> Task.await(Task.spawn(-> { show(mode, 400) }))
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
    ok(window) ->
      puts(Ui.run(window.screen, app(window, mode)))
      if mode == "asked"
        ask_and_go(window)
      end

    error(e) -> puts("no window: #{e.message}")
  end
end

def ask_and_go(window: Gpui.Window) -> Void
  Task.spawn(-> { choose(window) })
  Task.sleep(5)
end

def app(window: Gpui.Window, mode: String) -> Ui.App[Int, Int, Gpui.Event]
  Ui.App(
    model: 0,
    update: ->(count: Int, msg: Int) { update(window, mode, count + msg) },
    view: ->(_count: Int) { Node.Col([Ui.text("After"), Ui.canvas("red", "A red page")]) },
    paint: some(->(_count: Int, _key: String) { [Shape.Rect(0.0, 0.0, 1.0, 1.0, 0.0, 0xFFFF0000)] }),
    subscriptions: some(->(count: Int) { start(mode, count) }),
  )
end

def update(window: Gpui.Window, mode: String, count: Int) -> Ui.Step[Int, Int]
  case count
    1 if mode == "dialog" -> Ui.Step(model: 1, cmds: [Ui.Cmd.Run(-> { choose(window) }), Ui.Cmd.Run(&line)])
    1 -> Ui.Step(model: 1, cmds: [Ui.Cmd.Run(&line)])
    2 if mode == "late" -> Ui.Step(model: 2, cmds: [Ui.Cmd.Run(-> { choose(window) }), Ui.Cmd.Run(&line)])
    2 -> Ui.Step(model: 2, cmds: [Ui.Cmd.Quit])
    3 -> Ui.Step(model: 3, cmds: [Ui.Cmd.Quit])
    _ -> Ui.Step(model: count)
  end
end

def line() -> Int
  _ = gets()
  1
end

def choose(window: Gpui.Window) -> Int
  _ = Gpui.choose_files(window)
  0
end

def start(mode: String, count: Int) -> List[Ui.Sub[Int, Gpui.Event]]
  return [] if mode == "wait" or count > 0

  [Ui.Sub.Tick(50, 1)]
end

def cancel() -> Void
  opening = Task.spawn(-> { show("cancel", 400) })
  Task.sleep(5)
  Task.cancel(opening)
end
