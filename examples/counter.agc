import Gpui from "../src/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"

enum Msg
  Add
  Clear
end

def update(count: Int, msg: Msg) -> Ui.Step[Int, Msg]
  case msg
    Msg.Add -> Ui.Step(model: count + 1)
    Msg.Clear -> Ui.Step(model: 0)
  end
end

def view(count: Int) -> Node[Msg]
  Node.Box(
    Node.Col([
      Ui.text("#{count} taps", Ui.Look.Title),
      Node.Row([
        Ui.button("Add one", Msg.Add),
        Ui.button("Clear", Msg.Clear, tone: Ui.Tone.Quiet, enabled: count > 0),
      ]),
    ]),
  )
end

def main() -> Void
  app: Ui.App[Int, Msg, Gpui.Event] = Ui.App(model: 0, update: &update, view: &view)
  case Gpui.open("Counter", width: 320, height: 160)
    ok(window) -> puts(Ui.run(window.screen, app))
    error(e) -> IO.warn(e.message)
  end
end
