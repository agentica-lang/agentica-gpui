## A very small music player: `agentica player.agc PATH`, with a folder or one file of it.

import Gpui from "pkg/gpui/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"
import Model from "model"
import {Msg, Player} from "model"
import Playback from "playback"

def main() -> Void
  args = System.args()
  if args.size != 1
    IO.warn("usage: agentica player.agc PATH (a folder, or an MP3, FLAC or WAV file)")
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

def run(path: String) -> Result[Player]
  start = try opened(path)
  window = try Gpui.open("Player", width: 960, height: 640)
  # For a machine with no sound, such as the one of a test.
  sound = Playback.start(Playback.device(System.env("PLAYER_SILENT").ok?))
  art = try Path.resolve("#{System.program_name()}/../art")
  last = Ui.run(
    window.screen,
    Ui.App(
      model: start,
      update: ->(player: Player, msg: Msg) { update(sound, player, msg) },
      view: ->(player: Player) { view(art, player) },
      cmds: [Ui.Cmd.Run(-> { Msg.Volume(start.volume) })],
      subscriptions: some(&subscriptions),
    ),
  )

  Playback.stop(sound)
  last
end

# A file is one of its folder, and plays at once.
def opened(path: String) -> Result[Player]
  full = try Path.resolve(path)
  case File.stat(full)
    ok(info) if info.kind == "directory" -> ok(Player(tracks: Model.tracks(full, try Dir.list(full))))
    ok(_) ->
      folder = try Path.resolve("#{full}/..")
      Model.starting(Model.tracks(folder, try Dir.list(folder)), full.split("/").last)
    error(_) -> error("no file or folder at #{path}")
  end
end

def subscriptions(player: Player) -> List[Ui.Sub[Msg, Gpui.Event]]
  return [Ui.Sub.Tick(TICK_MS, Msg.Tick)] if player.playing

  []
end

# Gives the orders of the model to the sound, one list at a time.
def update(sound: Playback.Player, player: Player, msg: Msg) -> Ui.Step[Player, Msg]
  after = Model.update(player, msg)
  return Ui.Step(model: after) if after.busy or after.orders.empty?

  Ui.Step(
    model: after.with(busy: true, orders: []),
    cmds: [Ui.Cmd.Run(-> { Msg.Heard(Playback.perform(sound, after.orders)) })],
  )
end

def view(art: String, player: Player) -> Node[Msg]
  Node.Col([Node.Fill(Node.Row([Node.Fill(now_playing(art, player)), Node.Fill(Node.Box(tracks(player)))]))])
end

def picture(player: Player) -> String
  return "ribbons.webp" if player.playing

  "still.png"
end

def now_playing(art: String, player: Player) -> Node[Msg]
  title = "Pick a track"
  if player.tracks.empty?
    title = "No music in this folder"
  elsif player.current >= 0
    title = player.tracks[player.current].name
  end

  note = "#{player.current + 1} of #{player.tracks.size}"
  if player.problem != ""
    note = "This track cannot be played: #{player.problem}"
  elsif player.current < 0
    note = ""
  end

  Node.Col([
    Node.Fill(Ui.image("#{art}/#{picture(player)}", "Ribbons of light")),
    Ui.text(title, Ui.Look.Title, Ui.Align.Middle),
    Ui.text(note, Ui.Look.Note, Ui.Align.Middle),
    Node.Row([
      Ui.text(clock(player.position), Ui.Look.Note),
      Ui.slider(player.position, 0.0, player.length, ->(second: Float) { Msg.Seek(second) }),
      Ui.text(clock(player.length), Ui.Look.Note),
    ]),
    buttons(art, player),
    volume(player),
  ])
end

def buttons(art: String, player: Player) -> Node[Msg]
  last = player.tracks.size - 1
  previous = Msg.Pick(player.current - 1)
  following = Msg.Pick(player.current + 1)
  toggle = "Play"
  if player.playing
    toggle = "Pause"
  end

  icons = "#{art}/icons"
  quiet = Ui.Tone.Quiet
  Node.Row([
    Node.Spacer,
    Ui.icon_button("#{icons}/previous.svg", "Previous", previous, tone: quiet, enabled: player.current > 0),
    Ui.icon_button("#{icons}/#{toggle.downcase}.svg", toggle, Msg.Toggle, enabled: last >= 0),
    Ui.icon_button("#{icons}/next.svg", "Next", following, tone: quiet, enabled: player.current < last),
    Node.Spacer,
  ])
end

def volume(player: Player) -> Node[Msg]
  Node.Row([
    Ui.text("Volume", Ui.Look.Note),
    Ui.slider(player.volume, 0.0, 1.0, ->(share: Float) { Msg.Volume(share) }),
  ])
end

def tracks(player: Player) -> Node[Msg]
  rows: List[Node[Msg]] = []
  for track in player.tracks
    index = rows.size
    tone = Ui.Tone.Quiet
    if index == player.current
      tone = Ui.Tone.Strong
    end

    rows = rows.push(Ui.button(track.name, Msg.Pick(index), tone: tone))
  end

  count = "#{player.tracks.size} tracks"
  if player.tracks.size == 1
    count = "1 track"
  end

  Node.Col([Ui.text(count, Ui.Look.Note), Node.Scroll("tracks", Node.Col(rows))])
end

def clock(seconds: Float) -> String
  whole = seconds.to_i.unwrap_or(0)
  "#{whole / 60}:#{whole % 60 / 10}#{whole % 10}"
end
