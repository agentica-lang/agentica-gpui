import Disk from "../disk"
import Playlist from "../playlist"

def test_reads_back_what_it_writes() -> Result[Void]
  names = [
    "a b.mp3", "#1 Canción.mp3", " x.wav", "50%.mp3", "a\\b.mp3", "C:\\c.mp3", "http:/d.mp3", "two\nlines #.mp3",
    "e\r/f.mp3",
  ]

  paths = names.map { |name| "/my music/#{name}" } + ["/other/g.mp3", "/my music/a b.mp3"]
  text = Playlist.text(paths, "/my music")
  try Test.assert(text.start_with?("#EXTM3U\na b.mp3\n./#1 Canción.mp3\n"), text)
  try Test.eq(Playlist.parse(text, "/my music").paths, paths)
  Test.eq(Playlist.parse(Playlist.text(["/a.mp3"], ""), "").paths, ["/a.mp3"])
end

def test_reads_the_lists_of_other_programs() -> Result[Void]
  text = [
    "#{String.from_code(0xfeff)}#EXTM3U",
    "#EXTINF:12,Someone - #1",
    "",
    "album\\one.mp3",
    "../two.FLAC",
    "file:///music/th%C3%A9%20%23.wav",
    "file://localhost/four.mp3",
    "https://example.com/five.mp3",
    "file://server/six.mp3",
    "C:\\Music\\seven.mp3",
    "this.m3u8",
    "cover.jpg",
  ].join("\r\n")

  listed = Playlist.parse(text, "/lists")
  try Test.eq(listed.paths, ["/lists/album/one.mp3", "/lists/../two.FLAC", "/music/thé #.wav", "/four.mp3"])
  Test.eq(listed.left_out, 5)
end

def test_saves_a_list_and_opens_it_with_a_file_that_is_gone() -> Result[Void]
  folder = try Path.resolve("_build/lists")
  try Path.remove(folder)
  try Dir.mkdir("#{folder}/album")
  for name in ["a.mp3", "b.mp3", "cover.jpg"]
    try File.write_text("#{folder}/album/#{name}", "")
  end

  paths = ["#{folder}/album/b.mp3", "#{folder}/album/a.mp3", "#{folder}/gone.mp3"]
  path = try Disk.save("#{folder}/mine", paths)
  try Test.eq(path, "#{folder}/mine.m3u8")
  try Test.eq(try Disk.save(path, paths), path)
  # The dialog did not ask about this file.
  try Test.assert(not Disk.save("#{folder}/mine", paths).ok?, "it writes over a list")
  try Test.assert(not Disk.save("#{folder}/nowhere/mine", paths).ok?, "it saves in no folder")
  try Test.eq(try Dir.list(folder), ["album", "mine.m3u8"])

  opened = Disk.found([path])
  try Test.eq(opened.tracks.map { |track| track.path }, paths)
  try Test.eq(opened.tracks.map { |track| track.missing }, [false, false, true])
  # The argument of the program comes with its folder, and the rest is only what it was given.
  one = Disk.opened(paths[0])
  try Test.eq([one.tracks.size, one.start], [2, 1])
  dropped = Disk.found([paths[0], "#{folder}/album/cover.jpg", "#{folder}/album", "#{folder}/none.mp3"])
  try Test.eq([dropped.tracks.size, dropped.left_out], [3, 1])
  Test.assert(dropped.problem.start_with?("none.mp3 cannot be read: "), dropped.problem)
end

def test_a_folder_gives_the_music_of_the_folders_in_it() -> Result[Void]
  folder = try Path.resolve("_build/music")
  closed = "#{folder}/Closed"
  _ = File.chmod(closed, 0o700)
  try Path.remove(folder)
  names = [
    "b.mp3", "A/2.mp3", "A/1.mp3", "A/Live.mp3/1.wav", "Z/One/1.flac", "Z/9.mp3", ".hidden/no.mp3", "Closed/no.mp3",
  ]

  for name in names
    try Dir.mkdir(Playlist.folder_of("#{folder}/#{name}"))
    try File.write_text("#{folder}/#{name}", "")
  end

  try File.symlink("..", "#{folder}/A/loop")
  try File.chmod(closed, 0o000)
  # Root reads that folder all the same.
  root = Dir.list(closed).ok?
  found = Disk.found([folder])
  one = Disk.opened("#{folder}/A/2.mp3")
  try File.chmod(closed, 0o700)
  ours = found.tracks.map { |track| track.path }.select { |path| not path.include?("/Closed/") }
  sorted = ["b.mp3", "A/1.mp3", "A/2.mp3", "A/Live.mp3/1.wav", "Z/9.mp3", "Z/One/1.flac"]
  try Test.eq(ours, sorted.map { |name| "#{folder}/#{name}" })
  try Test.eq(found.closed == 0, root)
  # A file comes with those of its own folder.
  Test.eq([one.tracks.size, one.start], [2, 1])
end
