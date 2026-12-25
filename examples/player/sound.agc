## The sound of the player: miniaudio, which decodes MP3, FLAC and WAV by itself.

## `length` and `position` are in seconds, and zero with no track.
struct Status
  length: Float
  position: Float
  ended: Bool
end

enum Order
  Start(String)
  Play(Bool)
  Seek(Float)
  Volume(Float)
  Look
end

extern module "sound"
  resource Player
  ## `silent` plays to no device.
  compute def open(silent: Bool) -> Result[Player]
  compute def start(player: Player, path: String) -> Result[Void]
  compute def play(player: Player, on: Bool) -> Void
  compute def seek(player: Player, second: Float) -> Void
  compute def volume(player: Player, share: Float) -> Void
  compute def status(player: Player) -> Status
end

## Does the orders one after another. Two of these must not run at once.
def perform(player: Player, orders: List[Order]) -> Result[Status]
  outcome: Result[Void] = ok()
  for order in orders
    case order
      Order.Start(path) -> outcome = start(player, path)
      Order.Play(on) -> play(player, on)
      Order.Seek(second) -> seek(player, second)
      Order.Volume(share) -> volume(player, share)
      Order.Look -> next
    end
  end

  try outcome
  ok(status(player))
end
