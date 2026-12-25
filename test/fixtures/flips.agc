## Shows one picture after another, each before the last one is loaded, and stays at the last, after a press, for test/test_window.py.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"

LAST = 200

def main() -> Void
  folder = System.args()[0]
  app: Ui.App[Int, Int, Gpui.Event] = Ui.App(
    model: 0,
    update: ->(shown: Int, msg: Int) { Ui.Step(model: shown + msg) },
    view: ->(shown: Int) { view(folder, shown) },
    subscriptions: some(->(shown: Int) { ticks(shown) }),
  )

  case Gpui.open("Flips", width: 400, height: 640)
    ok(window) -> puts(Ui.run(window.screen, app))
    error(e) -> IO.warn(e.message)
  end
end

private

def view(folder: String, shown: Int) -> Node[Int]
  Node.Col([Ui.button("Start", 1), Ui.image("#{folder}/#{shown}.png")])
end

def ticks(shown: Int) -> List[Ui.Sub[Int, Gpui.Event]]
  return [Ui.Sub.Tick(10, 1)] if shown > 0 and shown < LAST

  []
end
