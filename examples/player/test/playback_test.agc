import Playback from "../playback"
import {Order} from "../model"

def test_a_seek_after_the_end_of_a_track_plays_from_there() -> Result[Void]
  sound = Playback.start(true)
  try Playback.perform(sound, [Order.Start(try silence())])
  Task.sleep(1500)
  try Test.eq((try Playback.perform(sound, [Order.Look])).ended, true)
  try Playback.perform(sound, [Order.Seek(0.2)])
  Task.sleep(300)
  playing = try Playback.perform(sound, [Order.Look])
  try Test.eq(playing.ended, false)
  try Test.assert(playing.position > 0.2, "it stays at #{playing.position}")

  try Playback.perform(sound, [Order.Play(false), Order.Seek(0.5)])
  Task.sleep(200)
  Test.eq((try Playback.perform(sound, [Order.Look])).position, 0.5)
end

def test_a_file_that_cannot_be_played_does_not_stop_the_next_one() -> Result[Void]
  sound = Playback.start(true)
  failed = Playback.perform(sound, [Order.Start("/nowhere.wav")])
  try Test.assert(not failed.ok?, "nothing plays")
  Test.eq((try Playback.perform(sound, [Order.Start(try silence())])).length, 1.0)
end

private

# A WAV file of one second: 8,000 samples of one byte.
def silence() -> Result[String]
  path = "_build/silence.wav"
  try Dir.mkdir("_build")
  format = [16, 0, 0, 0, 1, 0, 1, 0, 64, 31, 0, 0, 64, 31, 0, 0, 1, 0, 8, 0]
  header = ["RIFF".bytes, try Bytes.from_list([100, 31, 0, 0]), "WAVEfmt ".bytes, try Bytes.from_list(format)]
  data = ["data".bytes, try Bytes.from_list([64, 31, 0, 0]), try Bytes.from_list((0...8_000).to_a.map { |_| 128 })]
  file = try File.open(path, "write")
  try File.write_bytes(file, Bytes.concat(header + data))
  try File.close(file)
  ok(path)
end
