## An app of a user, for test/test_install.py: a red window that closes at a line, or the end, of the input.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node, Shape} from "pkg/ui/ui"

def main() -> Void
  app: Ui.App[Int, Int, Gpui.Event] = Ui.App(
    model: 0,
    update: &update,
    view: ->(_count: Int) { Node.Col([Ui.text("Installed"), Ui.canvas("red", "A red page")]) },
    paint: some(->(_count: Int, _key: String) { [Shape.Rect(0.0, 0.0, 1.0, 1.0, 0.0, 0xFFFF0000)] }),
    subscriptions: some(&start),
  )

  case Gpui.open("Installed", width: 400, height: 300)
    ok(window) -> puts(Ui.run(window.screen, app))
    error(e) -> puts("no window: #{e.message}")
  end
end

private

def start(count: Int) -> List[Ui.Sub[Int, Gpui.Event]]
  return [] if count > 0

  [Ui.Sub.Tick(50, 1)]
end

def update(count: Int, msg: Int) -> Ui.Step[Int, Int]
  return Ui.Step(model: count + msg, cmds: [Ui.Cmd.Run(&line)]) if count == 0

  Ui.Step(model: count + msg, cmds: [Ui.Cmd.Quit])
end

def line() -> Int
  _ = gets()
  1
end
