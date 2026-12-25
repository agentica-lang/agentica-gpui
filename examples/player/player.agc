## A very small music player: `agentica player.agc FOLDER`.

import Gpui from "pkg/gpui/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"
import Model from "model"
import {Msg, Player} from "model"
import Sound from "sound"

def main() -> Void
  args = System.args()
  if args.size != 1
    IO.warn("usage: agentica player.agc FOLDER")
    System.exit(2)
  end

  case run(args[0])
    ok(_) -> nil
    error(e) ->
      IO.warn(e.message)
      System.exit(1)
  end
end

private

TICK_MS = 500

def run(folder: String) -> Result[Player]
  tracks = Model.tracks(folder, try Dir.list(folder))
  screen = try Gpui.open("Player")
  # For a machine with no sound, such as the one of a test.
  sound = try Sound.open(System.env("PLAYER_SILENT").ok?)
  start = Player(tracks: tracks)
  Ui.run(
    screen,
    Ui.App(
      model: start,
      update: ->(player: Player, msg: Msg) { update(sound, player, msg) },
      view: &view,
      cmds: [Ui.Cmd.Run(-> { Msg.Volume(start.volume) })],
      subscriptions: some(&subscriptions),
    ),
  )
end

def subscriptions(player: Player) -> List[Ui.Sub[Msg, Int]]
  return [Ui.Sub.Tick(TICK_MS, Msg.Tick)] if player.playing

  []
end

# Gives the orders of the model to the sound, one list at a time.
def update(sound: Sound.Player, player: Player, msg: Msg) -> Ui.Step[Player, Msg]
  after = Model.update(player, msg)
  return Ui.Step(model: after) if after.busy or after.orders.empty?

  Ui.Step(
    model: after.with(busy: true, orders: []),
    cmds: [Ui.Cmd.Run(-> { Msg.Heard(Sound.perform(sound, after.orders)) })],
  )
end

def view(player: Player) -> Node[Msg]
  title = "Pick a track"
  if player.tracks.empty?
    title = "No music in this folder"
  elsif player.current >= 0
    title = player.tracks[player.current].name
  end

  note = "#{player.tracks.size} tracks"
  if player.problem != ""
    note = "This track cannot be played: #{player.problem}"
  end

  Node.Col([
    Ui.text(title, Ui.Look.Title),
    Ui.text(note, Ui.Look.Note),
    Node.Row([
      Ui.text(clock(player.position)),
      Ui.slider(player.position, 0.0, player.length, ->(second: Float) { Msg.Seek(second) }),
      Ui.text(clock(player.length)),
    ]),
    buttons(player),
    Node.Row([
      Ui.text("Volume", Ui.Look.Note),
      Ui.slider(player.volume, 0.0, 1.0, ->(share: Float) { Msg.Volume(share) }),
    ]),
    Node.Scroll("tracks", Node.Col(rows(player))),
  ])
end

def buttons(player: Player) -> Node[Msg]
  last = player.tracks.size - 1
  previous = Msg.Pick(player.current - 1)
  following = Msg.Pick(player.current + 1)
  toggle = "Play"
  if player.playing
    toggle = "Pause"
  end

  Node.Row([
    Node.Fill(Ui.button("Previous", previous, tone: Ui.Tone.Quiet, enabled: player.current > 0)),
    Node.Fill(Ui.button(toggle, Msg.Toggle, enabled: last >= 0)),
    Node.Fill(Ui.button("Next", following, tone: Ui.Tone.Quiet, enabled: player.current < last)),
  ])
end

def rows(player: Player) -> List[Node[Msg]]
  rows: List[Node[Msg]] = []
  for track in player.tracks
    index = rows.size
    tone = Ui.Tone.Quiet
    if index == player.current
      tone = Ui.Tone.Strong
    end

    rows = rows.push(Node.Row([Node.Fill(Ui.text(track.name)), Ui.button("Play", Msg.Pick(index), tone: tone)]))
  end

  rows
end

def clock(seconds: Float) -> String
  whole = seconds.to_i.unwrap_or(0)
  "#{whole / 60}:#{whole % 60 / 10}#{whole % 10}"
end
