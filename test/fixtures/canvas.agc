## A canvas with shapes of each kind, which leaves, comes back, moves and rests with each press, for
## test/test_window.py.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node, Shape} from "pkg/ui/ui"

GONE = 1
MOVES = 3

enum Msg
  Next
  Frame
end

struct Model
  step: Int = 0
  frames: Int = 0
end

def main() -> Void
  app: Ui.App[Model, Msg, Gpui.Event] = Ui.App(
    model: Model(),
    update: &update,
    view: &view,
    paint: some(&paint),
    subscriptions: some(&subscriptions),
  )

  case Gpui.open("Canvas", width: 400, height: 640)
    ok(window) -> puts(Ui.run(window.screen, app))
    error(e) -> IO.warn(e.message)
  end
end

private

def update(model: Model, msg: Msg) -> Ui.Step[Model, Msg]
  case msg
    Msg.Next -> Ui.Step(model: model.with(step: model.step + 1))
    Msg.Frame -> Ui.Step(model: model.with(frames: model.frames + 1))
  end
end

def subscriptions(model: Model) -> List[Ui.Sub[Msg, Gpui.Event]]
  return [Ui.Sub.Frames(33, -> { Msg.Frame })] if model.step == MOVES

  []
end

def view(model: Model) -> Node[Msg]
  button: Node[Msg] = Ui.button("Next", Msg.Next, tone: Ui.Tone.Quiet)
  return Node.Col([button]) if model.step == GONE

  Node.Col([button, Ui.canvas("shapes", "Shapes of each kind")])
end

def paint(model: Model, _key: String) -> List[Shape]
  if model.step >= MOVES
    color = 0xFFFF0000
    if (model.frames / 5) % 2 == 1
      color = 0xFF0000FF
    end

    return [Shape.Rect(0.0, 0.0, 1.0, 1.0, 0.0, color)]
  end

  [
    Shape.Rect(0.0, 0.0, 1.0, 1.0, 0.0, 0xFF202020),
    Shape.Rect(-0.5, -0.5, 0.6, 0.55, 0.0, 0xFFFF0000),
    Shape.Circle(0.5, 0.5, 0.25, 0xFF00FF00),
    Shape.Polygon([0.75, 0.0, 1.0, 0.0, 1.0, 0.5], 0xFF0000FF),
    Shape.Rect(0.1, 0.6, 0.001, 0.2, 0.0, 0xFFFFFFFF),
    Shape.Line(0.2, 0.92, 0.8, 0.92, 0.06, 0x80FFFFFF),
  ]
end
