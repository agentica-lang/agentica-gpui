import {Found, Msg, Order, Player, Status, Track} from "../model"
import Model from "../model"

def test_keeps_the_audio_files_with_any_name() -> Result[Void]
  names = ["01 Canción 🎵.mp3", "B.FLAC", "cover.jpg", "notes.wav.txt", "ñ.b.wav"]
  found = Model.tracks(names.map { |name| "/music/#{name}" })
  try Test.eq(found.map { |track| track.name }, ["01 Canción 🎵", "B", "ñ.b"])
  Test.eq(found[0].path, "/music/01 Canción 🎵.mp3")
end

def test_a_drop_starts_an_empty_player_and_goes_to_the_end_of_another() -> Result[Void]
  first = Model.update(player(0), Msg.Added(Found(tracks: Model.tracks(["/a.mp3", "/a.mp3"]))))
  try Test.eq(first.orders.last, Order.Start("/a.mp3", 0.0))
  second = Model.update(done(first), Msg.Added(Found(tracks: Model.tracks(["/b.mp3"]), left_out: 2)))
  try Test.eq(second.orders, [])
  try Test.eq(second.tracks.map { |track| track.path }, ["/a.mp3", "/a.mp3", "/b.mp3"])
  try Test.eq(second.notice, "2 left out: not a music file that can be read here")
  # Nothing to open leaves the list as it was.
  same = Model.update(second, Msg.Opened(Found(left_out: 1)))
  try Test.eq([same.tracks.size, same.orders.size], [3, 0])
  opened = Model.update(second, Msg.Opened(Found(tracks: Model.tracks(["/c.mp3", "/d.mp3"]), start: 1)))
  try Test.eq([opened.tracks.size, opened.current], [2, 1])
  many = Found(tracks: Model.tracks((0...10_050).to_a.map { |n| "/#{n}.mp3" }))
  cut = Model.update(opened, Msg.Added(many))
  try Test.eq([cut.tracks.size, many.tracks.size], [10_000, 10_050])
  Test.eq(cut.notice, "Too many files: the rest is left out")
end

def test_removes_the_row_that_was_pressed() -> Result[Void]
  playing = done(Model.update(player(4), Msg.Pick(2)))
  less = Model.update(playing, Msg.Remove(0))
  try Test.eq([less.tracks.size, less.current, less.orders.size], [3, 1, 0])
  # The second press of a double click is about the same row.
  try Test.eq(Model.update(less, Msg.Remove(0)), less)
  # The next one takes the place of the one that plays, and after the last one there is silence.
  next = Model.update(less, Msg.Remove(2))
  try Test.eq(next.orders, [Order.Start("/3", 0.0)])
  last = Model.update(done(next), Msg.Remove(3))
  try Test.eq([last.tracks.size, last.current], [1, -1])
  try Test.eq(last.orders, [Order.Stop])
  Test.eq(Model.update(done(next), Msg.Clear).orders, [Order.Stop])
end

def test_passes_over_a_file_that_is_gone_and_says_why_when_it_is_pressed() -> Result[Void]
  gone = Msg.Heard(error("nothing there", kind: "audio.not_found"))
  playing = done(Model.update(player(3), Msg.Pick(0)))
  passed = Model.update(done(Model.update(playing, heard(9.0, true))), gone)
  try Test.eq([passed.current, passed.orders.size], [2, 1])
  try Test.eq(passed.tracks.map { |track| track.missing }, [false, true, false])
  try Test.eq(Model.before(passed), some(0))
  pressed = Model.update(done(Model.update(passed, Msg.Pick(1))), gone)
  try Test.eq(pressed.playing, false)
  try Test.eq(pressed.problem, "there is no file at /1")
  # It is back when it plays.
  back = Model.update(done(Model.update(pressed, Msg.Toggle)), heard(1.0, false))
  try Test.eq(back.tracks[1].missing, false)
  lost = player(1).with(tracks: [Track(name: "0", path: "/0", missing: true)])
  Test.eq(Model.update(lost, Msg.Toggle).notice, "The files of this list are not there")
end

def test_asks_one_thing_at_a_time_and_saves_no_empty_list() -> Result[Void]
  try Test.eq(Model.update(player(0), Msg.Save), player(0))
  asking = Model.update(player(1), Msg.Save)
  try Test.eq(asking.asking, true)
  Test.eq(Model.update(Model.update(asking, Msg.Clear), Msg.Cancelled).asking, false)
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

def player(tracks: Int) -> Player
  Player(tracks: (0...tracks).to_a.map { |n| Track(name: "#{n}", path: "/#{n}", id: n) })
end

def done(player: Player) -> Player = player.with(orders: [])

def heard(position: Float, ended: Bool) -> Msg = Msg.Heard(ok(Status(length: 9.0, position: position, ended: ended)))
