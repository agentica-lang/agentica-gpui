## Pictures in a column, in a row and in the room that is left, with a missing one, for test/test_window.py.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"

def main() -> Void
  folder = System.args()[0]
  app: Ui.App[Int, Int, Gpui.Event] = Ui.App(
    model: 0,
    update: ->(count: Int, _msg: Int) { Ui.Step(model: count + 1, cmds: [Ui.Cmd.Quit]) },
    view: ->(_count: Int) { view(folder) },
  )

  case Gpui.open("Pictures", width: 400, height: 640)
    ok(window) -> puts(Ui.run(window.screen, app))
    error(e) -> IO.warn(e.message)
  end
end

private

def view(folder: String) -> Node[Int]
  Node.Col([
    Ui.image("#{folder}/wide.png"),
    Ui.image("#{folder}/small.png"),
    Node.Row([Ui.image("#{folder}/small.png"), Ui.image("#{folder}/shape.svg"), Ui.text("beside")]),
    Ui.image("#{folder}/missing.png"),
    Ui.image("#{folder}/missing.png", "The cover"),
    Node.Fill(Ui.image("#{folder}/wide.png")),
    Node.Scroll("list", Node.Col([Ui.text("Buttons with a text"), Ui.button("One", 1, tone: Ui.Tone.Quiet)])),
    Ui.icon_button("#{folder}/broken.svg", "Quit", 1),
  ])
end
