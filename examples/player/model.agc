## What the player shows and how a message changes it, with no window, no sound and no disk.

import Playlist from "playlist"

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
## `lists` counts the ones that were opened.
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
end

## `length` and `position` are in seconds, and zero with no track.
struct Status
  length: Float
  position: Float
  ended: Bool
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
end

## The paths that are music, in the same order.
def tracks(paths: List[String]) -> List[Track]
  paths.select { |path| Playlist.music?(path) }.map { |path| Track(name: name(path), path: path) }
end

## The id of the track before the current one, and of the one after it, that are there.
def before(player: Player) -> Optional[Int]
  there = player.tracks.take([player.current, 0].max.unwrap!).select { |track| not track.missing }
  return none if there.empty?

  some(there.last.id)
end

def after(player: Player) -> Optional[Int]
  index = playable(player, player.current + 1)
  return none if index < 0

  some(player.tracks[index].id)
end

## A list in the place of the one before. It starts with `playing`.
def opened(player: Player, found: Found, playing: Bool) -> Player
  return noticed(player, found) if found.tracks.empty?

  fresh = added(cleared(player).with(lists: player.lists + 1), found)
  return fresh if not playing

  passed(fresh, found.start)
end

def update(player: Player, msg: Msg) -> Player
  case msg
    Msg.Pick(id) -> begun(player.with(notice: ""), index_of(player, id), 0.0)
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
      return passed(player, 0) if player.current < 0

      asked(player.with(playing: not player.playing), [Order.Play(not player.playing)])
    Msg.Seek(second) -> asked(player.with(position: second), [Order.Seek(second)])
    Msg.Volume(share) -> asked(player.with(volume: share), [Order.Volume(share)])
    Msg.Tick ->
      return player if player.busy

      asked(player, [Order.Look])
    Msg.Heard(result) -> heard(player.with(busy: false), result)
  end
end

private

def name(path: String) -> String
  file = path.split("/").last
  file.split(".").take(file.split(".").size - 1).join(".")
end

def index_of(player: Player, id: Int) -> Int = player.tracks.find_index { |track| track.id == id }.unwrap_or(-1)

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
  noticed(player.with(tracks: player.tracks + more, last_id: id), whole)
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

def cleared(player: Player) -> Player = silent(player.with(tracks: [], notice: ""))

def silent(player: Player) -> Player
  asked(player.with(current: -1, playing: false, position: 0.0, length: 0.0, problem: ""), [Order.Stop])
end

def removed(player: Player, index: Int) -> Player
  return player if index < 0

  less = player.with(tracks: player.tracks.take(index) + player.tracks.drop(index + 1))
  return less if index > player.current
  return less.with(current: player.current - 1) if index < player.current

  following = playable(less, index)
  return silent(less) if not player.playing or following < 0

  begun(less, following, 0.0).with(passing: true)
end

# The first one from there that is not gone.
def passed(player: Player, from: Int) -> Player
  index = playable(player, from)
  return player if player.tracks.empty?
  return player.with(notice: "The files of this list are not there") if index < 0

  begun(player, index, 0.0).with(passing: true)
end

def asked(player: Player, orders: List[Order]) -> Player = player.with(orders: player.orders + orders)

def begun(player: Player, index: Int, second: Float) -> Player
  return player if index < 0 or index >= player.tracks.size

  started = player.with(current: index, playing: true, passing: false, position: second, length: 0.0, problem: "")
  asked(started, [Order.Start(player.tracks[index].path, second)])
end

# What the sound said is old when more orders wait for it, and it has no track after a problem.
def heard(player: Player, result: Result[Status]) -> Player
  case result
    ok(status) if player.orders.empty? and player.problem == "" ->
      now = marked(player, false).with(position: status.position, length: status.length)
      return now if not (status.ended and player.playing)
      return passed(now, player.current + 1) if playable(now, player.current + 1) >= 0

      asked(now.with(playing: false, position: 0.0), [Order.Play(false), Order.Seek(0.0)])
    ok(_) -> player
    error(_) if player.current < 0 or player.orders.any? { |order| start?(order) } -> player
    error(e) if e.is_a?("audio.not_found") -> gone(player)
    error(e) -> player.with(playing: false, problem: e.message)
  end
end

def gone(player: Player) -> Player
  after = marked(player, true)
  return passed(after, player.current + 1) if player.passing and playable(after, player.current + 1) >= 0

  after.with(playing: false, problem: "there is no file at #{player.tracks[player.current].path}")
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
