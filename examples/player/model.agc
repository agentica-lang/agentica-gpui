## What the player shows and how a message changes it, with no window and no sound.

FORMATS = [".mp3", ".flac", ".wav"]

struct Track
  name: String
  path: String
end

## `orders` wait for the sound, which does one list of them at a time: it is `busy` until `Msg.Heard` comes.
struct Player
  tracks: List[Track]
  current: Int = -1
  playing: Bool = false
  position: Float = 0.0
  length: Float = 0.0
  volume: Float = 0.8
  problem: String = ""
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
  Look
end

enum Msg
  Pick(Int)
  Toggle
  Seek(Float)
  Volume(Float)
  Tick
  Heard(Result[Status])
end

## The files of `names` that are audio, in the same order.
def tracks(folder: String, names: List[String]) -> List[Track] = names.flat_map { |name| track(folder, name).to_a }

## A player that starts with the file of that name.
def starting(tracks: List[Track], file: String) -> Result[Player]
  for index in 0...tracks.size
    return ok(picked(Player(tracks: tracks), index)) if tracks[index].path.end_with?("/#{file}")
  end

  error("#{file} is not an MP3, FLAC or WAV file")
end

def update(player: Player, msg: Msg) -> Player
  case msg
    Msg.Pick(index) -> picked(player, index)
    Msg.Toggle ->
      return begun(player, player.current, player.position) if player.problem != ""
      return picked(player, 0) if player.current < 0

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

def track(folder: String, name: String) -> Optional[Track]
  for format in FORMATS
    if name.downcase.end_with?(format)
      return some(Track(name: name.chars.take(name.size - format.size).join(""), path: "#{folder}/#{name}"))
    end
  end

  none
end

def asked(player: Player, orders: List[Order]) -> Player = player.with(orders: player.orders + orders)

def picked(player: Player, index: Int) -> Player = begun(player, index, 0.0)

def begun(player: Player, index: Int, second: Float) -> Player
  return player if index < 0 or index >= player.tracks.size

  started = player.with(current: index, playing: true, position: second, length: 0.0, problem: "")
  asked(started, [Order.Start(player.tracks[index].path, second)])
end

# What the sound said is old when more orders wait for it, and it has no track after a problem.
def heard(player: Player, result: Result[Status]) -> Player
  case result
    ok(status) if player.orders.empty? and player.problem == "" ->
      now = player.with(position: status.position, length: status.length)
      return now if not (status.ended and player.playing)
      return picked(now, player.current + 1) if player.current + 1 < player.tracks.size

      asked(now.with(playing: false, position: 0.0), [Order.Play(false), Order.Seek(0.0)])
    ok(_) -> player
    error(_) if player.orders.any? { |order| start?(order) } -> player
    error(e) -> player.with(playing: false, problem: e.message)
  end
end

def start?(order: Order) -> Bool
  case order
    Order.Start(_, _) -> true
    _ -> false
  end
end
