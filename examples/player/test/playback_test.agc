import Audio from "pkg/audio/audio"
import Playback from "../playback"
import {Remedy} from "../playback"
import {Order, Status} from "../model"

def test_a_seek_after_the_end_of_a_track_plays_from_there() -> Result[Void]
  sound = Playback.start(Playback.device(true))
  try Playback.perform(sound, [Order.Start(try silence(1), 0.0)])
  try seen(sound, ->(status: Status) { status.ended })
  try Playback.perform(sound, [Order.Seek(0.2)])
  try seen(sound, ->(status: Status) { not status.ended and status.position > 0.2 })

  try Playback.perform(sound, [Order.Play(false), Order.Seek(0.5)])
  Task.sleep(200)
  try Test.eq((try Playback.perform(sound, [Order.Look])).position, 0.5)
  Playback.stop(sound)
  ok()
end

def test_a_file_that_cannot_be_played_leaves_nothing_open() -> Result[Void]
  outputs: Channel[Audio.Output] = Channel.new(9)
  sound = Playback.start(faulty(outputs, no_failure()))
  good = Order.Start(try silence(1), 0.0)
  try Playback.perform(sound, [good])
  try Test.assert(not Playback.perform(sound, [Order.Start("/nowhere.wav", 0.0)]).ok?, "nothing plays")
  after = try Playback.perform(sound, [Order.Play(true), Order.Seek(0.5), Order.Look])
  try Test.eq(after.length, 0.0)
  try Test.eq((try Playback.perform(sound, [good])).length, 1.0)
  try Test.eq(closed(outputs), [true, true, false])
  Playback.stop(sound)
  Test.assert(not Task.alive?(sound.task), "the sound goes on")
end

def test_a_track_that_plays_after_a_broken_one_is_no_error() -> Result[Void]
  sound = Playback.start(Playback.device(true))
  bad = Order.Start("/nowhere.wav", 0.0)
  good = Order.Start(try silence(1), 0.0)
  try Test.eq((try Playback.perform(sound, [bad, good, Order.Volume(0.5)])).length, 1.0)
  try Test.assert(not Playback.perform(sound, [good, bad, Order.Volume(0.5)]).ok?, "nothing plays")
  Playback.stop(sound)
  ok()
end

def test_a_play_that_fails_goes_on_with_a_new_output() -> Result[Void]
  outputs: Channel[Audio.Output] = Channel.new(9)
  failures = no_failure()
  sound = Playback.start(faulty(outputs, failures))
  try Playback.perform(sound, [Order.Start(try silence(1), 0.0), Order.Play(false), Order.Seek(0.5)])
  try failures.send("audio.no_device", 0)
  status = try Playback.perform(sound, [Order.Play(true)])
  try Test.assert(status.position >= 0.5 and not status.ended, "it is at #{status.position}")
  try Test.eq(closed(outputs), [true, false])

  # The new output does not play either.
  try failures.send("audio.no_device", 0)
  try failures.send("audio.no_device", 0)
  try Test.assert(not Playback.perform(sound, [Order.Play(true)]).ok?, "it plays")
  try Test.eq(closed(outputs), [true])
  Playback.stop(sound)
  ok()
end

def test_a_device_that_takes_no_sound_gets_two_remedies_and_no_more() -> Result[Void]
  outputs: Channel[Audio.Output] = Channel.new(9)
  mute = faulty(outputs, no_failure()).with(playing: ->(_track: Audio.Track) { false })
  sound = Playback.start(mute)
  # The seconds before the device was lost are no sound since a remedy. The second round is as the first.
  for _ in 1..2
    try Playback.perform(sound, [Order.Start(try silence(5), 2.0), Order.Look, Order.Look])
    try Test.eq(closed(outputs), [true, false])
    try Test.assert(not Playback.perform(sound, [Order.Look]).ok?, "it goes on")
    try Test.assert(outputs.empty?, "it opens one more")
  end

  Playback.stop(sound)
  ok()
end

def test_a_sound_task_that_crashes_says_so_and_ends() -> Result[Void]
  crash = Playback.device(true).with(open: &broken)
  sound = Playback.start(crash)
  try Test.assert(not Playback.perform(sound, [Order.Start("/a.wav", 0.0)]).ok?, "it plays")
  Playback.stop(sound)
  ok()
end

def test_a_lost_device_gets_one_play_and_one_new_output() -> Result[Void]
  try Test.eq(Playback.remedy(0, 0.0), Remedy.Play)
  try Test.eq(Playback.remedy(1, 0.2), Remedy.Reopen)
  try Test.eq(Playback.remedy(2, 0.2), Remedy.GiveUp)
  # It worked again for a while.
  Test.eq(Playback.remedy(2, 5.0), Remedy.Play)
end

private

# Looks until the track is so.
def seen(sound: Playback.Player, so: Fn[Status, Bool]) -> Result[Void]
  for _ in 1..500
    return ok() if so.call(try Playback.perform(sound, [Order.Look]))

    Task.sleep(20)
  end

  error("not so after 10 seconds")
end

def no_failure() -> Channel[String]
  failures: Channel[String] = Channel.new(9)
  failures
end

def broken() -> Result[Audio.Output]
  outputs: List[Audio.Output] = []
  ok(outputs[0])
end

# Silent outputs, which it hands to the test. Each word of `failures` makes one play fail.
def faulty(outputs: Channel[Audio.Output], failures: Channel[String]) -> Playback.Device
  Playback.Device(
    open: -> {
      output = try Audio.open_silent()
      try outputs.send(output, 0)
      ok(output)
    },
    play: ->(track: Audio.Track) {
      case failures.recv(0)
        ok(failure) -> error(failure)
        error(_) -> Audio.play(track)
      end
    },
    playing: &Audio.playing?,
  )
end

# Whether each output that was opened since the last call is closed.
def closed(outputs: Channel[Audio.Output]) -> List[Bool]
  found: List[Bool] = []
  while not outputs.empty?
    found = found.push(Native.closed?(outputs.recv(0).unwrap!))
  end

  found
end

# A WAV file: 8,000 samples of one byte for each second.
def silence(seconds: Int) -> Result[String]
  path = "_build/silence#{seconds}.wav"
  size = 8_000 * seconds
  try Dir.mkdir("_build")
  format = [16, 0, 0, 0, 1, 0, 1, 0, 64, 31, 0, 0, 64, 31, 0, 0, 1, 0, 8, 0]
  header = ["RIFF".bytes, try number(size + 36), "WAVEfmt ".bytes, try Bytes.from_list(format)]
  data = ["data".bytes, try number(size), try Bytes.from_list((0...size).to_a.map { |_| 128 })]
  file = try File.open(path, "write")
  try File.write_bytes(file, Bytes.concat(header + data))
  try File.close(file)
  ok(path)
end

def number(n: Int) -> Result[Bytes] = Bytes.from_list([n % 256, (n / 256) % 256, n / 65_536, 0])
