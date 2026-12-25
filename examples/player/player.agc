## A very small music player: `agentica player.agc [PATH]`, with a folder, a file of it or a list.

import Gpui from "pkg/gpui/gpui"
import Ui from "pkg/ui/ui"
import {Node} from "pkg/ui/ui"
import Disk from "disk"
import Model from "model"
import {Look} from "picture"
import Picture from "picture"
import {Repeat} from "turns"
import {Msg, Player, Track} from "model"
import Playback from "playback"
import Playlist from "playlist"

def main() -> Void
  args = System.args()
  if args.size > 1
    IO.warn("usage: agentica player.agc [PATH] (a folder, an MP3, FLAC or WAV file, or an .m3u8 list)")
    System.exit(2)
  end

  case run(args)
    ok(_) -> nil
    error(e) ->
      IO.warn(e.message)
      System.exit(1)
  end
end

private

TICK_MS = 500
FRAME_MS = 33

# The rows are kept, and not made again for each second of a track: `ui` holds the last 64 trees, and a list is long.
struct Shown
  player: Player
  rows: Node[Msg]
end

def run(args: List[String]) -> Result[Shown]
  start = Player(seed: Random.seed())
  if not args.empty?
    start = (try opened(args[0])).with(seed: start.seed)
  end

  window = try Gpui.open("Player", width: 960, height: 640)
  # For a machine with no sound, such as the one of a test.
  sound = Playback.start(Playback.device(System.env("PLAYER_SILENT").ok?))
  art = try Path.resolve("#{System.program_name()}/../art")
  last = Ui.run(
    window.screen,
    Ui.App(
      model: Shown(player: start, rows: rows(art, start.tracks, start.current)),
      update: ->(shown: Shown, msg: Msg) { updated(art, shown, update(window, sound, shown.player, msg)) },
      view: ->(shown: Shown) { view(art, shown) },
      cmds: [Ui.Cmd.Run(-> { Msg.Volume(start.volume) })],
      paint: some(->(shown: Shown, _key: String) { Picture.shapes(shown.player.look, Model.scene(shown.player)) }),
      subscriptions: some(->(shown: Shown) { subscriptions(sound, shown.player) }),
    ),
  )

  Playback.stop(sound)
  last
end

# A file plays at once.
def opened(path: String) -> Result[Player]
  full = try Path.resolve(path)
  info = File.stat(full)
  return error("no file or folder at #{path}") if not info.ok?

  found = Disk.opened(full)
  return error(found.problem) if found.problem != ""
  if info.unwrap!.kind != "directory" and not Playlist.list?(full) and found.tracks.empty?
    return error("#{path} is not an MP3, FLAC or WAV file, nor a list")
  end

  ok(Model.opened(Player(), found, Playlist.music?(full)))
end

def subscriptions(sound: Playback.Player, player: Player) -> List[Ui.Sub[Msg, Gpui.Event]]
  events = [Ui.Sub.Events(->(event: Gpui.Event) { of_window(event) })]
  if player.playing
    events = events.push(Ui.Sub.Tick(TICK_MS, Msg.Tick))
  end

  if Model.moving?(player)
    events = events.push(Ui.Sub.Frames(FRAME_MS, -> { Msg.Frame(bands(sound)) }))
  end

  events
end

def bands(sound: Playback.Player) -> List[Float]
  case Playback.perform(sound, [])
    ok(status) -> status.bands
    error(_) -> []
  end
end

def of_window(event: Gpui.Event) -> Msg
  case event
    Gpui.Event.Dropped(paths) -> Msg.Dropped(paths)
  end
end

def updated(art: String, shown: Shown, step: Ui.Step[Player, Msg]) -> Ui.Step[Shown, Msg]
  before = shown.player
  after = step.model
  rows = shown.rows
  if after.current != before.current or after.tracks != before.tracks
    rows = rows(art, after.tracks, after.current)
  end

  Ui.Step(model: Shown(player: after, rows: rows), cmds: step.cmds)
end

# The disk and the dialogs have commands of their own. The sound gets the orders of the model, one list at a time.
def update(window: Gpui.Window, sound: Playback.Player, player: Player, msg: Msg) -> Ui.Step[Player, Msg]
  after = Model.update(player, msg)
  asks = after.asking and not player.asking
  cmds: List[Ui.Cmd[Msg]] = []
  case msg
    Msg.OpenFiles if asks -> cmds = [Ui.Cmd.Run(-> { of_dialog(Gpui.choose_files(window)) })]
    Msg.OpenFolder if asks -> cmds = [Ui.Cmd.Run(-> { of_folder(Gpui.choose_folder(window)) })]
    Msg.Save if asks -> cmds = [Ui.Cmd.Run(-> { asked_to_save(window, player.tracks) })]
    Msg.Dropped(paths) -> cmds = [Ui.Cmd.Run(-> { Msg.Added(Disk.found(paths)) })]
    _ -> nil
  end

  return Ui.Step(model: after, cmds: cmds) if after.busy or after.orders.empty?

  Ui.Step(
    model: after.with(busy: true, orders: []),
    cmds: cmds.push(Ui.Cmd.Run(-> { Msg.Heard(Playback.perform(sound, after.orders)) })),
  )
end

def of_folder(chosen: Result[Optional[String]]) -> Msg
  case chosen
    ok(some(path)) -> of_dialog(ok([path]))
    ok(none) -> Msg.Cancelled
    error(e) -> of_dialog(error(e))
  end
end

def of_dialog(chosen: Result[List[String]]) -> Msg
  case chosen
    ok(paths) if paths.empty? -> Msg.Cancelled
    ok(paths) -> Msg.Opened(Disk.found(paths))
    error(e) -> Msg.Opened(Model.Found(problem: e.message))
  end
end

def asked_to_save(window: Gpui.Window, tracks: List[Track]) -> Msg
  paths = tracks.map { |track| track.path }
  case Gpui.choose_save(window, Playlist.folder_of(paths[0]), "music.m3u8")
    ok(some(path)) -> Msg.Saved(Disk.save(path, paths))
    ok(none) -> Msg.Cancelled
    error(e) -> Msg.Saved(error(e))
  end
end

def view(art: String, shown: Shown) -> Node[Msg]
  Node.Col([Node.Fill(Node.Row([Node.Fill(now_playing(art, shown.player)), Node.Fill(Node.Box(tracks(art, shown)))]))])
end

def picture(art: String, player: Player) -> Node[Msg]
  return Ui.canvas("picture", "The sound that plays") if player.look != Look.Ribbons
  return Ui.image("#{art}/ribbons.webp", "Ribbons of light") if player.playing

  Ui.image("#{art}/still.png", "Ribbons of light")
end

def now_playing(art: String, player: Player) -> Node[Msg]
  title = "Pick a track"
  if player.tracks.empty?
    title = "No music yet"
  elsif player.current >= 0
    title = player.tracks[player.current].name
  end

  note = "#{player.current + 1} of #{player.tracks.size}"
  if player.problem != ""
    note = "This track cannot be played: #{player.problem}"
  elsif player.tracks.empty?
    note = ""
  elsif player.current < 0
    note = ""
  end

  Node.Col([
    Node.Fill(picture(art, player)),
    Ui.text(title, Ui.Look.Title, Ui.Align.Middle),
    Ui.text(note, Ui.Look.Note, Ui.Align.Middle),
    Node.Row([
      Ui.text(clock(player.position), Ui.Look.Note),
      Ui.slider(player.position, 0.0, player.length, ->(second: Float) { Msg.Seek(second) }),
      Ui.text(clock(player.length), Ui.Look.Note),
    ]),
    buttons(art, player),
    volume(art, player),
  ])
end

def buttons(art: String, player: Player) -> Node[Msg]
  before = Model.before(player)
  after = Model.after(player)
  toggle = "Play"
  if player.playing
    toggle = "Pause"
  end

  icons = "#{art}/icons"
  quiet = Ui.Tone.Quiet
  Node.Row([
    Node.Spacer,
    Ui.icon_button("#{icons}/previous.svg", "Previous", to(before), tone: quiet, enabled: before.some?),
    Ui.icon_button("#{icons}/#{toggle.downcase}.svg", toggle, Msg.Toggle, enabled: not player.tracks.empty?),
    Ui.icon_button("#{icons}/next.svg", "Next", to(after), tone: quiet, enabled: after.some?),
    Node.Spacer,
  ])
end

def to(track: Optional[Int]) -> Msg = Msg.Pick(track.unwrap_or(-1))

def volume(art: String, player: Player) -> Node[Msg]
  Node.Row([
    Ui.text("Volume", Ui.Look.Note),
    Ui.slider(player.volume, 0.0, 1.0, ->(share: Float) { Msg.Volume(share) }),
    tool(art, "options", "Options", Msg.Options, true),
  ])
end

# What a row shows comes from these alone, which `updated` compares.
def rows(art: String, tracks: List[Track], current: Int) -> Node[Msg]
  cross = "#{art}/icons/remove.svg"
  rows: List[Node[Msg]] = []
  for track in tracks
    tone = Ui.Tone.Quiet
    if rows.size == current
      tone = Ui.Tone.Strong
    end

    row = [Node.Fill(Ui.button(track.name, Msg.Pick(track.id), tone: tone))]
    if track.missing
      row = row.push(Ui.text("missing", Ui.Look.Note))
    end

    remove = Ui.icon_button(cross, "Remove", Msg.Remove(track.id), tone: Ui.Tone.Quiet)
    rows = rows.push(Node.Row(row.push(remove)))
  end

  Node.Col(rows)
end

def tracks(art: String, shown: Shown) -> Node[Msg]
  player = shown.player
  head = [tools(art, player)]
  if player.notice != ""
    head = head.push(Ui.text(player.notice, Ui.Look.Note))
  end

  if player.options
    head = head.push(options(player))
  end

  return Node.Col([Node.Col(head)] + how_to_start()) if player.tracks.empty?

  # It stays where it was scrolled to while its place in the tree and its key are the same: not in another list.
  Node.Col([Node.Col(head), Node.Scroll("tracks #{player.lists}", shown.rows)])
end

def options(player: Player) -> Node[Msg]
  looks = [Look.Ribbons, Look.Bars, Look.Rings, Look.Wave]
  repeats = [Repeat.Off, Repeat.All, Repeat.One]
  Node.Col([
    Ui.text("Picture", Ui.Look.Note),
    Ui.choice(
      ["3D", "Bars", "Rings", "Wave"],
      looks.find_index { |look| look == player.look }.unwrap_or(0),
      ->(at: Int) { Msg.Look(looks[at]) },
    ),
    Ui.text("Repeat", Ui.Look.Note),
    Ui.choice(
      ["Off", "All", "One"],
      repeats.find_index { |repeat| repeat == player.repeat }.unwrap_or(0),
      ->(at: Int) { Msg.Repeat(repeats[at]) },
    ),
    Ui.toggle("Shuffle", player.shuffle, ->(on: Bool) { Msg.Shuffle(on) }),
    Ui.button("Close the options", Msg.Options, tone: Ui.Tone.Quiet),
  ])
end

def how_to_start() -> List[Node[Msg]]
  hint: Node[Msg] = Ui.text("Open a folder, or drop music here", Ui.Look.Note, Ui.Align.Middle)
  [Node.Fill(Node.Spacer), hint, Node.Fill(Node.Spacer)]
end

def tools(art: String, player: Player) -> Node[Msg]
  count = "#{player.tracks.size} tracks"
  if player.tracks.size == 1
    count = "1 track"
  end

  full = not player.tracks.empty?
  Node.Row([
    Node.Fill(Ui.text(count, Ui.Look.Note)),
    Node.Row([
      tool(art, "files", "Open files or a list", Msg.OpenFiles, not player.asking),
      tool(art, "folder", "Open a folder", Msg.OpenFolder, not player.asking),
      tool(art, "save", "Save the list", Msg.Save, full and not player.asking),
      tool(art, "clear", "Clear the list", Msg.Clear, full),
    ]),
  ])
end

def tool(art: String, icon: String, label: String, msg: Msg, enabled: Bool) -> Node[Msg]
  Ui.icon_button("#{art}/icons/#{icon}.svg", label, msg, tone: Ui.Tone.Quiet, enabled: enabled)
end

def clock(seconds: Float) -> String
  whole = seconds.to_i.unwrap_or(0)
  "#{whole / 60}:#{whole % 60 / 10}#{whole % 10}"
end
