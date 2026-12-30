## What a program does after its window, for test/test_after.py: it always prints "after" and ends with the status 3.
##
## - `quit`: the app ends by itself.
## - `wait`: the app ends when its window is closed. The window is red.
## - `task`: the task that opened the window ends, and the program goes on.
## - `cancel`: the task is cancelled while it opens the window.
## - `size`: the window cannot open.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node, Shape} from "pkg/ui/ui"

def main() -> Void
  case System.args()[0]
    "quit" -> show(true)
    "wait" -> show(false)
    "task" -> Task.await(Task.spawn(&opened, 400))
    "cancel" -> cancel()
    _ -> opened(0)
  end

  Task.sleep(500)
  puts("after")
  System.exit(3)
end

private

def show(quits: Bool) -> Void
  app: Ui.App[Int, Int, Gpui.Event] = Ui.App(
    model: 0,
    update: ->(count: Int, msg: Int) { update(count + msg) },
    view: ->(_count: Int) { Node.Col([Ui.text("After"), Ui.canvas("red", "A red page")]) },
    paint: some(->(_count: Int, _key: String) { [Shape.Rect(0.0, 0.0, 1.0, 1.0, 0.0, 0xFFFF0000)] }),
    subscriptions: some(->(_count: Int) { ticks(quits) }),
  )

  case Gpui.open("After", width: 400, height: 300)
    ok(window) -> puts(Ui.run(window.screen, app))
    error(e) -> puts("no window: #{e.message}")
  end
end

def update(count: Int) -> Ui.Step[Int, Int]
  return Ui.Step(model: count, cmds: [Ui.Cmd.Quit]) if count == 20

  Ui.Step(model: count)
end

def ticks(quits: Bool) -> List[Ui.Sub[Int, Gpui.Event]]
  return [Ui.Sub.Tick(50, 1)] if quits

  []
end

def opened(width: Int) -> Void
  case Gpui.open("After", width: width, height: 300)
    ok(_) -> puts("open")
    error(e) -> puts("no window: #{e.message}")
  end
end

def cancel() -> Void
  opening = Task.spawn(&opened, 400)
  Task.sleep(5)
  Task.cancel(opening)
end
