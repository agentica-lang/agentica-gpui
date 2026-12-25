## What the player shows and how a message changes it, with no window, no sound and no disk.

import {Look, Scene} from "picture"
import Picture from "picture"
import Playlist from "playlist"
import Turns from "turns"
import {Repeat} from "turns"

## `id` names a row while it is in the list, as the same file may be there twice.
struct Track
  name: String
  path: String
  id: Int = 0
  missing: Bool = false
end

## What came from the disk: `closed` folders cannot be read, and `cut` says that there is more. `start` is the one to
## begin with.
struct Found
  tracks: List[Track] = []
  left_out: Int = 0
  closed: Int = 0
  cut: Bool = false
  problem: String = ""
  start: Int = 0
end

## `orders` wait for the sound, which does one list of them at a time: it is `busy` until `Msg.Heard` comes. `passing`
## says that nobody picked the track, so that one that is gone is passed over. `notice` is about the list, and
## `lists` counts the ones that were opened. `deck` has the ids in the order of a shuffle, which comes from `seed`.
struct Player
  tracks: List[Track] = []
  current: Int = -1
  playing: Bool = false
  passing: Bool = false
  position: Float = 0.0
  length: Float = 0.0
  volume: Float = 0.8
  problem: String = ""
  notice: String = ""
  lists: Int = 0
  last_id: Int = 0
  asking: Bool = false
  orders: List[Order] = []
  busy: Bool = false
  options: Bool = false
  look: Look = Look.Ribbons
  repeat: Repeat = Repeat.Off
  shuffle: Bool = false
  deck: List[Int] = []
  seed: Int = 0
  scene: Optional[Scene] = none
end

## The ids of the tracks before and after the current one, that are there.
struct Sides
  before: Optional[Int]
  after: Optional[Int]
end

## `length` and `position` are in seconds, and zero with no track. `bands` is how strong the sound is now, from low to high.
struct Status
  length: Float
  position: Float
  ended: Bool
  bands: List[Float] = []
end

enum Order
  ## The file, and the second where it starts.
  Start(String, Float)
  Play(Bool)
  Seek(Float)
  Volume(Float)
  Stop
  Look
end

enum Msg
  ## The track with that id.
  Pick(Int)
  Previous
  Next
  Remove(Int)
  Clear
  ## These four are work for the disk, and the ones after them what came of it.
  OpenFiles
  OpenFolder
  Save
  Dropped(List[String])
  Cancelled
  Opened(Found)
  Added(Found)
  Saved(Result[String])
  Toggle
  Seek(Float)
  Volume(Float)
  Tick
  Heard(Result[Status])
  ## The bands for the next frame of the picture, the only thing that it changes.
  Frame(List[Float])
  Options
  Look(Look)
  Repeat(Repeat)
  Shuffle(Bool)
end

## The paths that are music, in the same order.
def tracks(paths: List[String]) -> List[Track]
  paths.select { |path| Playlist.music?(path) }.map { |path| Track(name: name(path), path: path) }
end

def sides(player: Player) -> Sides
  ids = in_order(player)
  Sides(before: beside(player, ids, -1), after: beside(player, ids, 1))
end

def scene(player: Player) -> Scene = player.scene.unwrap_or(Picture.rest())

## Whether the picture needs frames.
def moving?(player: Player) -> Bool = player.look != Look.Ribbons and Picture.moving?(scene(player), player.playing)

## A list in the place of the one before. It starts with `playing`.
def opened(player: Player, found: Found, playing: Bool) -> Player
  return noticed(player, found) if found.tracks.empty?

  fresh = added(cleared(player).with(lists: player.lists + 1), found)
  return fresh if not playing

  start = playable(fresh, found.start)
  return started(fresh) if player.shuffle or start < 0

  passed(fresh, some(fresh.tracks[start].id))
end

def update(player: Player, msg: Msg) -> Player
  case msg
    Msg.Pick(id) -> begun(player.with(notice: "", deck: picked(player, id)), index_of(player, id), 0.0)
    Msg.Previous -> begun(player.with(notice: ""), index_of(player, sides(player).before.unwrap_or(-1)), 0.0)
    Msg.Next -> begun(player.with(notice: ""), index_of(player, sides(player).after.unwrap_or(-1)), 0.0)
    Msg.Remove(id) -> removed(player.with(notice: ""), index_of(player, id))
    Msg.Clear -> cleared(player)
    Msg.Save if player.tracks.empty? -> player
    Msg.OpenFiles, Msg.OpenFolder, Msg.Save -> player.with(asking: true, notice: "")
    Msg.Dropped(_) -> player
    Msg.Cancelled -> player.with(asking: false)
    Msg.Opened(found) -> opened(player.with(asking: false), found, true)
    Msg.Added(found) ->
      return opened(player, found, true) if player.tracks.empty?

      added(player, found)
    Msg.Saved(ok(path)) -> player.with(asking: false, notice: "Saved as #{path}")
    Msg.Saved(error(e)) -> player.with(asking: false, notice: "The list is not saved: #{e.message}")
    Msg.Toggle ->
      return begun(player, player.current, player.position) if player.problem != ""
      return started(player) if player.current < 0

      asked(awake(player.with(playing: not player.playing)), [Order.Play(not player.playing)])
    Msg.Seek(second) -> asked(player.with(position: second), [Order.Seek(second)])
    Msg.Volume(share) -> asked(player.with(volume: share), [Order.Volume(share)])
    Msg.Tick ->
      return player if player.busy

      asked(player, [Order.Look])
    Msg.Heard(result) -> heard(player.with(busy: false), result)
    Msg.Frame(bands) -> player.with(scene: some(Picture.moved(scene(player), bands)))
    Msg.Options -> player.with(options: not player.options)
    Msg.Look(look) -> player.with(look: look)
    Msg.Repeat(repeat) -> player.with(repeat: repeat)
    Msg.Shuffle(on) ->
      # The one that plays is the first of the order.
      shuffled = dealt(player.with(shuffle: on, deck: []), player.tracks.map { |track| track.id })
      shuffled.with(deck: picked(shuffled.with(current: -1), current_id(player)))
  end
end

private

def name(path: String) -> String
  file = path.split("/").last
  file.split(".").take(file.split(".").size - 1).join(".")
end

def index_of(player: Player, id: Int) -> Int = player.tracks.find_index { |track| track.id == id }.unwrap_or(-1)

def current_id(player: Player) -> Int
  return -1 if player.current < 0

  player.tracks[player.current].id
end

def dealt(player: Player, ids: List[Int]) -> Player
  return player.with(deck: []) if not player.shuffle

  deal = Turns.shuffled(ids, player.seed)
  player.with(deck: player.deck + deal.ids, seed: deal.seed)
end

# The deck with that track right after the current one, or first when there is none, so that the others keep
# their turn.
def picked(player: Player, id: Int) -> List[Int]
  current = current_id(player)
  return player.deck if id == current or not player.deck.include?(id)

  others = player.deck.select { |other| other != id }
  place = others.find_index { |other| other == current }.unwrap_or(-1) + 1
  others.take(place) + [id] + others.drop(place)
end

# With the current one, and without the others that are gone.
def in_order(player: Player) -> List[Int]
  current = current_id(player)
  ids = player.tracks.select { |track| not track.missing or track.id == current }.map { |track| track.id }
  return ids if not player.shuffle

  known: Map[Int, Bool] = {}
  for id in ids
    known = known.put(id, true)
  end

  player.deck.select { |id| known.key?(id) }
end

def after(player: Player) -> Optional[Int] = sides(player).after

def beside(player: Player, ids: List[Int], step: Int) -> Optional[Int]
  case Turns.neighbour(ids, current_id(player), step, player.repeat == Repeat.All)
    some(id) if player.current < 0 or id != current_id(player) or not player.tracks[player.current].missing -> some(id)
    _ -> none
  end
end

def playable(player: Player, from: Int) -> Int
  for index in from...player.tracks.size
    return index if not player.tracks[index].missing
  end

  -1
end

# At the end, and only with tracks that are there.
def added(player: Player, found: Found) -> Player
  room = found.tracks.take(Playlist.MOST_TRACKS - player.tracks.size)
  id = player.last_id
  more: List[Track] = []
  for track in room
    id += 1
    more = more.push(track.with(id: id))
  end

  whole = found.with(cut: found.cut or found.tracks.size > room.size)
  larger = player.with(tracks: player.tracks + more, last_id: id)
  noticed(dealt(larger, more.map { |track| track.id }), whole)
end

def noticed(player: Player, found: Found) -> Player
  return player.with(notice: found.problem) if found.problem != ""
  return player.with(notice: "Too many files: the rest is left out") if found.cut
  return player.with(notice: "Folders that cannot be read: #{found.closed}") if found.closed > 0
  if found.left_out > 0
    return player.with(notice: "#{found.left_out} left out: not a music file that can be read here")
  end

  return player.with(notice: "No MP3, FLAC or WAV file there") if found.tracks.empty?

  player.with(notice: "")
end

def cleared(player: Player) -> Player = silent(player.with(tracks: [], deck: [], notice: ""))

def silent(player: Player) -> Player
  asked(player.with(current: -1, playing: false, position: 0.0, length: 0.0, problem: ""), [Order.Stop])
end

def removed(player: Player, index: Int) -> Player
  return player if index < 0

  less = player.with(tracks: player.tracks.take(index) + player.tracks.drop(index + 1))
  return less if index > player.current
  return less.with(current: player.current - 1) if index < player.current

  following = after(player)
  return silent(less) if not player.playing or following.none? or following == some(current_id(player))

  passed(less.with(current: -1), following)
end

# From silence, with the first one in the order.
def started(player: Player) -> Player
  return player if player.tracks.empty?

  first = after(player.with(current: -1))
  return player.with(notice: "The files of this list are not there") if first.none?

  passed(player, first)
end

# Nobody picked the track with that id.
def passed(player: Player, id: Optional[Int]) -> Player
  begun(player, index_of(player, id.unwrap_or(-1)), 0.0).with(passing: true)
end

def asked(player: Player, orders: List[Order]) -> Player = player.with(orders: player.orders + orders)

def begun(player: Player, index: Int, second: Float) -> Player
  return player if index < 0 or index >= player.tracks.size

  fresh = player.with(current: index, playing: true, passing: false, position: second, length: 0.0, problem: "")
  asked(awake(fresh), [Order.Start(player.tracks[index].path, second)])
end

# The picture waits for sound again.
def awake(player: Player) -> Player = player.with(scene: some(scene(player).with(quiet: 0)))

# What the sound said is old when more orders wait for it, and it has no track after a problem.
def heard(player: Player, result: Result[Status]) -> Player
  case result
    ok(status) if player.orders.empty? and player.problem == "" ->
      now = marked(player, false).with(position: status.position, length: status.length)
      if Picture.sounds?(status.bands)
        now = awake(now)
      end

      return now if not (status.ended and player.playing)
      return begun(now, now.current, 0.0) if now.repeat == Repeat.One
      return passed(now, after(now)) if after(now).some?

      asked(now.with(playing: false, position: 0.0), [Order.Play(false), Order.Seek(0.0)])
    ok(_) -> player
    error(_) if player.current < 0 or player.orders.any? { |order| start?(order) } -> player
    error(e) if e.is_a?("audio.not_found") -> gone(player)
    error(e) -> player.with(playing: false, problem: e.message)
  end
end

def gone(player: Player) -> Player
  lost = marked(player, true)
  return passed(lost, after(lost)) if player.passing and after(lost).some?

  lost.with(playing: false, problem: "there is no file at #{player.tracks[player.current].path}")
end

def marked(player: Player, missing: Bool) -> Player
  index = player.current
  return player if index < 0 or player.tracks[index].missing == missing

  track = player.tracks[index].with(missing: missing)
  player.with(tracks: player.tracks.take(index) + [track] + player.tracks.drop(index + 1))
end

def start?(order: Order) -> Bool
  case order
    Order.Start(_, _) -> true
    _ -> false
  end
end
