## Does the orders of the model with the package `audio`.

import Audio from "pkg/audio/audio"
import {Order, Status} from "model"

WAIT_MS = 60_000

struct Request
  orders: List[Order]
  answer: Channel[Result[Status]]
end

## Starts the task that has the sound, as a track ends with the task that loaded it. `silent` plays to no device.
def start(silent: Bool) -> Channel[Request]
  requests: Channel[Request] = Channel.new(4)
  Task.spawn(-> { serve(requests, Sound(silent: silent)) })
  requests
end

## Does the orders one after another, and says how the track is after them.
def perform(requests: Channel[Request], orders: List[Order]) -> Result[Status]
  answer: Channel[Result[Status]] = Channel.new(1)
  try requests.send(Request(orders: orders, answer: answer), WAIT_MS)
  result = try answer.recv(WAIT_MS)
  result
end

private

struct Deck
  output: Audio.Output
  track: Audio.Track
  path: String
end

## `stuck` is the position where the device last stopped taking sound.
struct Sound
  silent: Bool
  deck: Optional[Deck] = none
  volume: Float = 1.0
  wanted: Bool = false
  stuck: Float = -1.0
end

def serve(requests: Channel[Request], first: Sound) -> Void
  sound = first
  while true
    case requests.recv(WAIT_MS)
      ok(request) ->
        outcome: Result[Void] = ok()
        for order in request.orders
          case done(sound, order)
            ok(after) -> sound = after
            error(e) ->
              sound = stopped(sound)
              outcome = error(e)
          end
        end

        case outcome
          ok(_) -> _ = request.answer.send(ok(status(sound)), 0)
          error(e) -> _ = request.answer.send(error(e), 0)
        end

      error(_) -> return if requests.closed?
    end
  end
end

def done(sound: Sound, order: Order) -> Result[Sound]
  case order
    Order.Start(path) -> started(stopped(sound), path, 0.0)
    Order.Volume(share) ->
      case sound.deck
        some(deck) -> Audio.set_volume(deck.track, share)
        none -> nil
      end

      ok(sound.with(volume: share))
    Order.Play(on) -> play(sound.with(wanted: on))
    Order.Seek(second) ->
      case sound.deck
        # A place that cannot be read leaves the track where it was.
        some(deck) -> _ = Audio.seek(deck.track, second)
        none -> nil
      end

      play(sound)
    Order.Look -> looked(sound)
  end
end

# The device is opened again for each track, so that a new one is found.
def started(sound: Sound, path: String, second: Float) -> Result[Sound]
  output = try opened(sound.silent)
  track = try Audio.load(output, path)
  Audio.set_volume(track, sound.volume)
  try Audio.seek(track, second)
  play(sound.with(deck: some(Deck(output: output, track: track, path: path)), wanted: true))
end

def opened(silent: Bool) -> Result[Audio.Output]
  return Audio.open_silent() if silent

  Audio.open()
end

def play(sound: Sound) -> Result[Sound]
  case sound.deck
    some(deck) if sound.wanted -> try Audio.play(deck.track)
    some(deck) -> Audio.pause(deck.track)
    none -> nil
  end

  ok(sound)
end

# A track that should play and does not has lost its device: `play` starts it, and when that is not enough a new output
# goes on from there.
def looked(sound: Sound) -> Result[Sound]
  case sound.deck
    some(deck) if sound.wanted and not Audio.playing?(deck.track) and not Audio.ended?(deck.track) ->
      position = Audio.position(deck.track)
      again = sound.with(stuck: position)
      return play(again) if position != sound.stuck

      started(stopped(again), deck.path, position)
    _ -> ok(sound)
  end
end

def stopped(sound: Sound) -> Sound
  case sound.deck
    some(deck) ->
      Native.close(deck.track)
      Native.close(deck.output)
    none -> nil
  end

  sound.with(deck: none, wanted: false)
end

def status(sound: Sound) -> Status
  case sound.deck
    some(deck) ->
      Status(length: Audio.length(deck.track), position: Audio.position(deck.track), ended: Audio.ended?(deck.track))
    none -> Status(length: 0.0, position: 0.0, ended: false)
  end
end
