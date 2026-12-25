## Prints the paths that are dropped on it and those that its dialogs give, for test/test_window.py.

import Gpui from "../../src/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"

enum Msg
  Files
  Folder
  Save
  Dropped(List[String])
  Said(String)
end

def main() -> Void
  window = Gpui.open("Files", width: 400, height: 640).unwrap!
  app: Ui.App[Int, Msg, Gpui.Event] = Ui.App(
    model: 0,
    update: ->(said: Int, msg: Msg) { update(window, said, msg) },
    view: &view,
    subscriptions: some(&dropped),
  )

  puts(Ui.run(window.screen, app))
end

private

def dropped(_said: Int) -> List[Ui.Sub[Msg, Gpui.Event]] = [Ui.Sub.Events(->(event: Gpui.Event) { paths(event) })]

def paths(event: Gpui.Event) -> Msg
  case event
    Gpui.Event.Dropped(paths) -> Msg.Dropped(paths)
  end
end

def update(window: Gpui.Window, said: Int, msg: Msg) -> Ui.Step[Int, Msg]
  case msg
    Msg.Files -> asked(said, -> { "files #{Gpui.choose_files(window)}" })
    Msg.Folder -> asked(said, -> { "folder #{Gpui.choose_folder(window)}" })
    Msg.Save -> asked(said, -> { "save #{Gpui.choose_save(window, "/tmp", "list.m3u8")}" })
    Msg.Dropped(paths) ->
      puts("dropped #{paths.size} #{paths}")
      Ui.Step(model: said + 1)
    Msg.Said(line) ->
      puts(line)
      Ui.Step(model: said + 1)
  end
end

def asked(said: Int, ask: Fn[String]) -> Ui.Step[Int, Msg]
  Ui.Step(model: said, cmds: [Ui.Cmd.Run(-> { Msg.Said(ask.call()) })])
end

def view(said: Int) -> Node[Msg]
  parts: List[Node[Msg]] = [
    Ui.text("#{said} answers"),
    Ui.button("Files", Msg.Files),
    Ui.button("Folder", Msg.Folder),
    Ui.button("Save", Msg.Save),
  ]

  Node.Col(parts.map { |part| Node.Fill(part) })
end
