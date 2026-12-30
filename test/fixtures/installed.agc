## An app of a user, for test/test_install.py: it opens a window and closes it after a moment.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"

def main() -> Void
  app: Ui.App[Int, Int, Gpui.Event] = Ui.App(
    model: 0,
    update: ->(count: Int, _msg: Int) { Ui.Step(model: count + 1, cmds: [Ui.Cmd.Quit]) },
    view: ->(_count: Int) { Ui.text("Installed") },
    subscriptions: some(->(_count: Int) { [Ui.Sub.Tick(500, 1)] }),
  )

  case Gpui.open("Installed", width: 320, height: 160)
    ok(window) -> puts(Ui.run(window.screen, app))
    error(e) -> puts("no window: #{e.message}")
  end
end
