## Does the orders of the model with the package `audio`.

import Audio from "pkg/audio/audio"
import {Order, Status} from "model"
import Picture from "picture"

WAIT_MS = 1000

## A device that takes this many seconds of sound works again.
WORKS_S = 1.0

struct Request
  orders: List[Order]
  answer: Channel[Result[Status]]
end

struct Player
  requests: Channel[Request]
  task: Task[Result[Void]]
end

## The part of `audio` that a device which goes away changes, so that a test can play one.
struct Device
  open: Fn[Result[Audio.Output]]
  play: Fn[Audio.Track, Result[Void]]
  playing: Fn[Audio.Track, Bool]
end

enum Remedy
  Play
  Reopen
  GiveUp
end

## The output of the system, or one that plays to no device.
def device(silent: Bool) -> Device
  open = &Audio.open
  if silent
    open = &Audio.open_silent
  end

  Device(open: open, play: &Audio.play, playing: &Audio.playing?)
end

## Starts the task that has the sound, as a track ends with the task that loaded it.
def start(device: Device) -> Player
  requests: Channel[Request] = Channel.new(4)
  Player(requests: requests, task: Task.spawn(-> { serve(device, requests) }))
end

## Ends the sound. It waits for it at most a second.
def stop(player: Player) -> Void
  player.requests.close
  _ = Task.await(player.task, WAIT_MS)
end

## What to do with a track that stopped by itself, after `tries` remedies and so many seconds of sound since the last.
def remedy(tries: Int, played: Float) -> Remedy
  return Remedy.Play if tries == 0 or played >= WORKS_S
  return Remedy.Reopen if tries == 1

  Remedy.GiveUp
end

## Does the orders one after another, and says how the track is after them. With none it only looks.
def perform(player: Player, orders: List[Order]) -> Result[Status]
  answer: Channel[Result[Status]] = Channel.new(1)
  try player.requests.send(Request(orders: orders, answer: answer), WAIT_MS)
  # A long file can take its time to load.
  while Task.alive?(player.task)
    case answer.recv(WAIT_MS)
      ok(result) -> return result
      error(_) -> next
    end
  end

  error("the player has no sound any more")
end

private

struct Deck
  output: Audio.Output
  track: Audio.Track
  path: String
end

## `lost` is where the device last stopped taking sound, and `tries` counts the remedies since it worked.
struct Sound
  deck: Optional[Deck] = none
  volume: Float = 1.0
  wanted: Bool = false
  lost: Float = 0.0
  tries: Int = 0
end

def serve(device: Device, requests: Channel[Request]) -> Result[Void]
  sound = Sound()
  while true
    case requests.recv(60_000)
      ok(request) ->
        outcome: Result[Void] = ok()
        for order in request.orders
          case done(device, sound, order)
            ok(after) ->
              sound = after
              # The problem of the file before is over.
              if start?(order)
                outcome = ok()
              end

            error(e) ->
              sound = stopped(sound)
              outcome = error(e)
          end
        end

        case outcome
          ok(_) -> _ = request.answer.send(ok(status(sound)), 0)
          error(e) -> _ = request.answer.send(error(e), 0)
        end

      error(_) -> break if requests.closed?
    end
  end

  ok()
end

def start?(order: Order) -> Bool
  case order
    Order.Start(_, _) -> true
    _ -> false
  end
end

def done(device: Device, sound: Sound, order: Order) -> Result[Sound]
  case order
    Order.Start(path, second) -> started(device, stopped(sound).with(tries: 0), path, second)
    Order.Volume(share) ->
      case sound.deck
        some(deck) -> Audio.set_volume(deck.track, share)
        none -> nil
      end

      ok(sound.with(volume: share))
    Order.Play(on) -> play(device, sound.with(wanted: on, tries: 0))
    Order.Seek(second) ->
      case sound.deck
        # A place that cannot be read leaves the track where it was.
        some(deck) -> _ = Audio.seek(deck.track, second)
        none -> nil
      end

      play(device, sound.with(tries: 0))
    Order.Stop -> ok(stopped(sound))
    Order.Look -> looked(device, sound)
  end
end

# The output is opened again for each track, so that the device of now is found.
def started(device: Device, sound: Sound, path: String, second: Float) -> Result[Sound]
  output = try device.open.call()
  case Audio.load(output, path)
    ok(track) ->
      deck = Deck(output: output, track: track, path: path)
      Audio.set_volume(track, sound.volume)
      _ = Audio.seek(track, second)
      case device.play.call(track)
        ok(_) -> ok(sound.with(deck: some(deck), wanted: true))
        error(e) ->
          close(deck)
          error(e)
      end

    error(e) ->
      Native.close(output)
      error(e)
  end
end

def play(device: Device, sound: Sound) -> Result[Sound]
  case sound.deck
    some(deck) if sound.wanted ->
      case device.play.call(deck.track)
        ok(_) -> ok(sound)
        error(_) -> reopened(device, sound, deck)
      end

    some(deck) ->
      Audio.pause(deck.track)
      ok(sound)
    none -> ok(sound)
  end
end

# A track that should play and does not, before its end, has lost its device.
def looked(device: Device, sound: Sound) -> Result[Sound]
  case sound.deck
    some(deck) if sound.wanted and not device.playing.call(deck.track) and not Audio.ended?(deck.track) ->
      position = Audio.position(deck.track)
      case remedy(sound.tries, position - sound.lost)
        Remedy.Play -> play(device, sound.with(lost: position, tries: 1))
        Remedy.Reopen -> reopened(device, sound, deck)
        Remedy.GiveUp -> error("the sound output does not take any sound")
      end

    _ -> ok(sound)
  end
end

# The same track at the same place, on a new output.
def reopened(device: Device, sound: Sound, deck: Deck) -> Result[Sound]
  position = Audio.position(deck.track)
  close(deck)
  started(device, sound.with(deck: none, lost: position, tries: 2), deck.path, position)
end

def stopped(sound: Sound) -> Sound
  case sound.deck
    some(deck) -> close(deck)
    none -> nil
  end

  sound.with(deck: none, wanted: false)
end

def close(deck: Deck) -> Void
  Native.close(deck.track)
  Native.close(deck.output)
end

def status(sound: Sound) -> Status
  case sound.deck
    some(deck) ->
      Status(
        length: Audio.length(deck.track),
        position: Audio.position(deck.track),
        ended: Audio.ended?(deck.track),
        bands: Audio.bands(deck.track, Picture.BANDS),
      )
    none -> Status(length: 0.0, position: 0.0, ended: false)
  end
end
