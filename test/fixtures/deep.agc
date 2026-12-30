## Shows a tree as deep as the window takes, 200 widgets, one in another, over a green page.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node, Shape} from "pkg/ui/ui"

def main() -> Void
  app: Ui.App[Int, Int, Gpui.Event] = Ui.App(
    model: 0,
    update: ->(model: Int, _msg: Int) { Ui.Step(model: model) },
    view: &view,
    paint: some(->(_model: Int, _key: String) { [Shape.Rect(0.0, 0.0, 1.0, 1.0, 0.0, 0xFF00FF00)] }),
  )

  puts(Ui.run(Gpui.open("Deep").unwrap!.screen, app))
end

def view(_model: Int) -> Node[Int]
  node: Node[Int] = Ui.text("The bottom")
  for _ in 1..99
    node = Node.Scroll("deep", Node.Box(node))
  end

  Node.Col([node, Ui.canvas("green", "A green page")])
end
