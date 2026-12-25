import {Found, Msg, Order, Player, Status, Track} from "../model"
import Model from "../model"
import {Look} from "../picture"
import {Repeat} from "../turns"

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
  try Test.eq(Model.sides(passed).before, some(0))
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

def test_a_shuffle_plays_each_track_once_and_goes_back() -> Result[Void]
  first = done(Model.update(player(8), Msg.Pick(3)))
  playing = Model.update(first, Msg.Shuffle(true))
  try Test.eq([playing.current, playing.orders.size], [3, 0])
  # Two that come later are played too, and one that left is not.
  more = Model.update(playing, Msg.Added(Found(tracks: Model.tracks(["/a.mp3", "/b.mp3"]))))
  order = to_the_end(Model.update(more, Msg.Remove(5)))
  try Test.eq(order.sort, ["/0", "/1", "/2", "/3", "/4", "/6", "/7", "/a.mp3", "/b.mp3"])
  try Test.eq(order[0], "/3")
  try Test.assert(order != order.sort, "the shuffle keeps the order")
  other = to_the_end(Model.update(first.with(seed: 7), Msg.Shuffle(true)))
  try Test.assert(other != to_the_end(playing), "each seed gives the same order")

  next = Model.update(playing, Msg.Next)
  try Test.eq(Model.sides(next).before, some(3))
  try Test.eq(Model.sides(playing).before, none)
  try Test.eq(Model.update(next, Msg.Previous).current, 3)
  # The next one takes the place of the one that plays and leaves, and the rest follow.
  less = done(Model.update(next, Msg.Remove(Model.sides(playing).after.unwrap!)))
  try Test.eq(less.playing, true)
  left = to_the_end(less)
  try Test.eq([left.size, (left + ["/3"]).uniq.size], [6, 7])
  # Without the shuffle the list goes on from the track that plays.
  Test.eq(Model.sides(Model.update(playing, Msg.Shuffle(false))).after, some(4))
end

def test_a_track_that_is_picked_in_a_shuffle_leaves_the_others_to_play() -> Result[Void]
  every = (0...10).to_a.map { |n| "/#{n}" }
  silent = Model.update(player(10), Msg.Shuffle(true))
  for id in 0...10
    try Test.eq(to_the_end(done(Model.update(silent, Msg.Pick(id)))).sort, every)
  end

  playing = done(Model.update(silent, Msg.Pick(3)))
  for id in [0, 1, 2, 4, 5, 6, 7, 8, 9]
    picked = done(Model.update(playing, Msg.Pick(id)))
    try Test.eq((["/3"] + to_the_end(picked)).sort, every)
    # The one before is the one that was heard.
    try Test.eq(Model.sides(picked).before, some(3))
  end

  # One that was heard already plays again, and the others keep their turn.
  second = done(Model.update(playing, Msg.Next))
  again = done(Model.update(second, Msg.Pick(3)))
  try Test.eq(Model.sides(again).before, some(second.current))
  try Test.eq(to_the_end(again).sort, every.select { |path| path != "/#{second.current}" })

  # In the middle: 3 and the second one were heard, and the last one of the order is picked.
  last = to_the_end(second).last
  third = done(Model.update(second, Msg.Pick(second.tracks.find_index { |track| track.path == last }.unwrap!)))
  try Test.eq(Model.sides(third).before, some(second.current))
  Test.eq((["/3", "/#{second.current}"] + to_the_end(third)).sort, every)
end

def test_repeats_all_or_one() -> Result[Void]
  last = done(Model.update(player(3), Msg.Pick(2)))
  all = Model.update(last, Msg.Repeat(Repeat.All))
  try Test.eq([Model.sides(last).after, Model.sides(all).after, Model.sides(all).before], [none, some(0), some(1)])
  try Test.eq(Model.update(all, heard(9.0, true)).orders, [Order.Start("/0", 0.0)])
  one = Model.update(last, Msg.Repeat(Repeat.One))
  try Test.eq(Model.update(one, heard(9.0, true)).orders, [Order.Start("/2", 0.0)])

  try Test.eq([Model.update(one, Msg.Previous).current, Model.update(one, Msg.Next).orders.size], [1, 0])

  shuffled = Model.update(all, Msg.Shuffle(true))
  order = to_the_end(shuffled)
  try Test.eq(order.size, 4)
  try Test.eq([order.take(3).sort, order.drop(3)], [["/0", "/1", "/2"], ["/2"]])

  # When all the files are gone it ends.
  gone = Msg.Heard(error("nothing there", kind: "audio.not_found"))
  lost = Model.update(all, heard(9.0, true))
  for _ in 0...3
    lost = Model.update(done(lost), gone)
  end

  Test.eq([lost.playing, lost.tracks.all? { |track| track.missing }], [false, true])
end

def test_the_picture_asks_for_frames_only_while_it_moves() -> Result[Void]
  playing = done(Model.update(player(1), Msg.Pick(0)))
  try Test.eq(Model.moving?(playing), false)
  bars = Model.update(playing, Msg.Look(Look.Bars))
  try Test.eq([Model.moving?(bars), Model.moving?(Model.update(player(1), Msg.Look(Look.Bars)))], [true, false])
  silent = bars
  for _ in 0...40
    silent = Model.update(silent, Msg.Frame([0.0]))
  end

  try Test.eq(Model.moving?(silent), false)
  # The sound comes back.
  loud = Msg.Heard(ok(Status(length: 9.0, position: 3.0, ended: false, bands: [0.5])))
  Test.eq(Model.moving?(Model.update(silent, loud)), true)
end

def test_an_empty_folder_plays_nothing() -> Result[Void] = Test.eq(Model.update(player(0), Msg.Toggle), player(0))

private

def player(tracks: Int) -> Player
  Player(tracks: (0...tracks).to_a.map { |n| Track(name: "#{n}", path: "/#{n}", id: n) }, last_id: tracks)
end

# The files that play one after another until there is silence, or the first one comes again.
def to_the_end(player: Player) -> List[String]
  paths = [player.tracks[player.current].path]
  while player.playing and paths.drop(1).all? { |path| path != paths[0] }
    player = done(Model.update(player, heard(9.0, true)))
    if player.playing
      paths = paths.push(player.tracks[player.current].path)
    end
  end

  paths
end

def done(player: Player) -> Player = player.with(orders: [])

def heard(position: Float, ended: Bool) -> Msg = Msg.Heard(ok(Status(length: 9.0, position: position, ended: ended)))
