## Shows a tree as deep as the window takes: 200 widgets, one in another.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"

def main() -> Void
  app: Ui.App[Int, Int, Gpui.Event] = Ui.App(
    model: 0,
    update: ->(model: Int, _msg: Int) { Ui.Step(model: model) },
    view: &view,
  )

  puts(Ui.run(Gpui.open("Deep").unwrap!.screen, app))
end

def view(_model: Int) -> Node[Int]
  node: Node[Int] = Node.Box(Ui.text("The bottom"))
  for _ in 1..99
    node = Node.Scroll("deep", Node.Box(node))
  end

  node
end
