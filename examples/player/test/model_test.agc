import {Msg, Order, Player, Status, Track} from "../model"
import Model from "../model"

def test_keeps_the_audio_files_with_any_name() -> Result[Void]
  names = ["01 Canción 🎵.mp3", "B.FLAC", "cover.jpg", "notes.wav.txt", "ñ.wav"]
  found = Model.tracks("/music", names)
  try Test.eq(found.map { |track| track.name }, ["01 Canción 🎵", "B", "ñ"])
  Test.eq(found[0].path, "/music/01 Canción 🎵.mp3")
end

def test_starts_with_the_file_that_it_opened() -> Result[Void]
  tracks = Model.tracks("/music", ["a.mp3", "ba.mp3", "cover.jpg"])
  started = try Model.starting(tracks, "ba.mp3")
  try Test.eq([started.current, started.tracks.size], [1, 2])
  try Test.eq(started.orders, [Order.Start("/music/ba.mp3", 0.0)])
  Test.assert(not Model.starting(tracks, "cover.jpg").ok?, "a picture plays")
end

def test_plays_each_track_after_the_other_and_stops_after_the_last() -> Result[Void]
  first = done(Model.update(player(2), Msg.Pick(0)))
  second = Model.update(first, heard(9.0, true))
  try Test.eq([second.current, second.orders.size], [1, 1])
  try Test.eq(second.orders, [Order.Start("/1", 0.0)])
  last = Model.update(done(second), heard(9.0, true))
  try Test.eq(last.playing, false)
  Test.eq(last.orders, [Order.Play(false), Order.Seek(0.0)])
end

def test_a_late_answer_does_not_move_the_position_that_the_user_chose() -> Result[Void]
  playing = done(Model.update(player(1), Msg.Pick(0)))
  moved = Model.update(playing, Msg.Seek(42.0))
  try Test.eq(Model.update(moved, heard(3.0, true)).position, 42.0)
  Test.eq(Model.update(done(moved), heard(42.5, false)).position, 42.5)
end

def test_a_file_that_is_not_audio_stops_and_says_why() -> Result[Void]
  failed = Msg.Heard(error("no backend"))
  stopped = Model.update(done(Model.update(player(2), Msg.Pick(0))), failed)
  try Test.eq([stopped.problem], ["no backend"])
  try Test.eq(stopped.playing, false)
  # The next press tries the same file again, and an answer about the last file does not stop a new one.
  try Test.eq(Model.update(stopped, Msg.Toggle).orders, [Order.Start("/0", 0.0)])
  Test.eq(Model.update(Model.update(stopped, Msg.Pick(1)), failed).playing, true)
end

def test_a_track_that_lost_its_sound_goes_on_from_there() -> Result[Void]
  playing = Model.update(done(Model.update(player(1), Msg.Pick(0))), heard(4.0, false))
  stopped = Model.update(playing, Msg.Heard(error("no device")))
  # The sound has no track now, and says zero.
  louder = Model.update(done(Model.update(stopped, Msg.Volume(1.0))), heard(0.0, false))
  Test.eq(Model.update(louder, Msg.Toggle).orders, [Order.Start("/0", 4.0)])
end

def test_an_empty_folder_plays_nothing() -> Result[Void] = Test.eq(Model.update(player(0), Msg.Toggle), player(0))

private

def player(tracks: Int) -> Player = Player(tracks: (0...tracks).to_a.map { |n| Track(name: "#{n}", path: "/#{n}") })

def done(player: Player) -> Player = player.with(orders: [])

def heard(position: Float, ended: Bool) -> Msg = Msg.Heard(ok(Status(length: 9.0, position: position, ended: ended)))
