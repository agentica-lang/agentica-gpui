import Sound from "../sound"
import {Order} from "../sound"

def test_a_seek_after_the_end_of_a_track_plays_from_there() -> Result[Void]
  player = try Sound.open(true)
  try Sound.perform(player, [Order.Start(try silence())])
  Task.sleep(1500)
  try Test.eq((try Sound.perform(player, [Order.Look])).ended, true)
  try Sound.perform(player, [Order.Seek(0.2)])
  Task.sleep(300)
  playing = try Sound.perform(player, [Order.Look])
  try Test.eq(playing.ended, false)
  try Test.assert(playing.position > 0.2, "it stays at #{playing.position}")

  try Sound.perform(player, [Order.Play(false), Order.Seek(0.5)])
  Task.sleep(200)
  Test.eq((try Sound.perform(player, [Order.Look])).position, 0.5)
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
