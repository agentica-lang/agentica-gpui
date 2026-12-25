## Does the orders of the model with the package `audio`.

import Audio from "pkg/audio/audio"
import {Order, Status} from "model"

WAIT_MS = 60_000

## A device that takes this many seconds of sound works again.
WORKS_S = 1.0

struct Request
  orders: List[Order]
  answer: Channel[Result[Status]]
end

struct Player
  requests: Channel[Request]
  task: Task[Void]
end

enum Remedy
  Play
  Reopen
  GiveUp
end

## Starts the task that has the sound, as a track ends with the task that loaded it. `silent` plays to no device.
def start(silent: Bool) -> Player
  requests: Channel[Request] = Channel.new(4)
  Player(requests: requests, task: Task.spawn(-> { serve(requests, Sound(silent: silent)) }))
end

## Ends the sound. It waits for it at most a second.
def stop(player: Player) -> Void
  player.requests.close
  _ = Task.await(player.task, 1000)
end

## What to do with a track that stopped by itself, after `tries` remedies and so many seconds of sound since the last.
def remedy(tries: Int, played: Float) -> Remedy
  return Remedy.Play if tries == 0 or played >= WORKS_S
  return Remedy.Reopen if tries == 1

  Remedy.GiveUp
end

## Does the orders one after another, and says how the track is after them.
def perform(player: Player, orders: List[Order]) -> Result[Status]
  answer: Channel[Result[Status]] = Channel.new(1)
  try player.requests.send(Request(orders: orders, answer: answer), WAIT_MS)
  result = try answer.recv(WAIT_MS)
  result
end

private

struct Deck
  output: Audio.Output
  track: Audio.Track
  path: String
end

## `lost` is where the device last stopped taking sound, and `tries` counts the remedies since it worked.
struct Sound
  silent: Bool
  deck: Optional[Deck] = none
  volume: Float = 1.0
  wanted: Bool = false
  lost: Float = 0.0
  tries: Int = 0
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
    Order.Start(path) -> started(stopped(sound).with(tries: 0), path, 0.0)
    Order.Volume(share) ->
      case sound.deck
        some(deck) -> Audio.set_volume(deck.track, share)
        none -> nil
      end

      ok(sound.with(volume: share))
    Order.Play(on) -> play(sound.with(wanted: on, tries: 0))
    Order.Seek(second) ->
      case sound.deck
        # A place that cannot be read leaves the track where it was.
        some(deck) -> _ = Audio.seek(deck.track, second)
        none -> nil
      end

      play(sound.with(tries: 0))
    Order.Look -> looked(sound)
  end
end

# The output is opened again for each track, so that the device of now is found.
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

# A track that should play and does not, before its end, has lost its device.
def looked(sound: Sound) -> Result[Sound]
  case sound.deck
    some(deck) if sound.wanted and not Audio.playing?(deck.track) and not Audio.ended?(deck.track) ->
      position = Audio.position(deck.track)
      case remedy(sound.tries, position - sound.lost)
        Remedy.Play -> play(sound.with(lost: position, tries: 1))
        Remedy.Reopen -> started(stopped(sound).with(lost: position, tries: 2), deck.path, position)
        Remedy.GiveUp -> error("the sound output does not take any sound")
      end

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
