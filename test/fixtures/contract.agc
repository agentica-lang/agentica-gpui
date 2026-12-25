## Prints what crosses the screen, both ways, for test/test_window.py. The checkbox refuses every value.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"
import Wire from "pkg/ui/wire"

enum Msg
  Press
  On(Bool)
  Agree
  Pick(Int)
  Slide(Float)
  Quit
end

struct Model
  presses: Int = 0
  on: Bool = false
  picked: Int = 0
  slid: Float = 0.0
end

def main() -> Void
  screen = logged(Gpui.open("Contract", width: 400, height: 640).unwrap!.screen)
  app: Ui.App[Model, Msg, Gpui.Event] = Ui.App(model: Model(), update: &update, view: &view)
  case Ui.run(screen, app)
    ok(model) -> puts("ended #{model.presses}")
    error(e) -> puts("failed #{e.message}")
  end

  # An app that goes on after its window is closed hears of it.
  return if System.args().empty?

  while true
    case screen.next_event.call(50)
      ok(_) -> next
      error(e) ->
        puts("gone #{e.message}")
        break
    end
  end
end

private

def logged(screen: Ui.Screen[Gpui.Event]) -> Ui.Screen[Gpui.Event]
  Ui.Screen(
    draw: ->(lines: List[Wire.Line], same: Bool, heard: Int) {
      result = screen.draw.call(lines, same, heard)
      puts("draw #{result} same #{same} heard #{heard}")
      result
    },
    next_event: ->(ms: Int) { said(screen.next_event.call(ms)) },
  )
end

def said(result: Result[Optional[Ui.Event[Gpui.Event]]]) -> Result[Optional[Ui.Event[Gpui.Event]]]
  case result
    ok(some(event)) -> puts("event #{event}")
    _ -> nil
  end

  result
end

def update(model: Model, msg: Msg) -> Ui.Step[Model, Msg]
  case msg
    Msg.Press -> Ui.Step(model: model.with(presses: model.presses + 1))
    Msg.On(on) -> Ui.Step(model: model.with(on: on))
    Msg.Agree -> Ui.Step(model: model)
    Msg.Pick(index) -> Ui.Step(model: model.with(picked: index))
    Msg.Slide(to) -> Ui.Step(model: model.with(slid: to))
    Msg.Quit -> Ui.Step(model: model, cmds: [Ui.Cmd.Quit])
  end
end

# Ten parts of the same height, so that a test knows where each one is.
def view(model: Model) -> Node[Msg]
  parts: List[Node[Msg]] = [
    Ui.text("#{model.presses} presses", Ui.Look.Title),
    Ui.button("Press", Msg.Press),
    Ui.button("Never", Msg.Press, enabled: false),
    Ui.toggle("On", model.on, ->(on: Bool) { Msg.On(on) }),
    Ui.checkbox("I agree", false, ->(_on: Bool) { Msg.Agree }),
    Ui.choice(["One", "Two", "Three"], model.picked, ->(index: Int) { Msg.Pick(index) }),
    Ui.slider(model.slid, 0.0, 1.0, ->(to: Float) { Msg.Slide(to) }),
    Ui.progress(model.slid),
    Ui.field("name", "", ->(_text: String) { Msg.Quit }),
    Ui.button("Quit", Msg.Quit, tone: Ui.Tone.Quiet),
  ]

  Node.Col(parts.map { |part| Node.Fill(part) })
end
