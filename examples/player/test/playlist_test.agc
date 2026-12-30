import Disk from "../disk"
import Playlist from "../playlist"

def test_reads_back_what_it_writes() -> Result[Void]
  names = [
    "a b.mp3", "#1 Canción.mp3", " x.wav", "50%.mp3", "a\\b.mp3", "C:\\c.mp3", "http:/d.mp3", "two\nlines #.mp3",
    "e\r/f.mp3",
  ]

  paths = (
    names.map { |name| "/my music/#{name}" } +
    ["/other/g.mp3", "/:/h.mp3", "/my music//i.mp3", "/my music/a b.mp3"]
  )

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
    "C:/Music/eight.mp3",
    "this.m3u8",
    "cover.jpg",
  ].join("\r\n")

  listed = Playlist.parse(text, "/lists")
  try Test.eq(listed.paths, ["/lists/album/one.mp3", "/lists/../two.FLAC", "/music/thé #.wav", "/four.mp3"])
  Test.eq(listed.left_out, 6)
end

def test_reads_the_lists_of_windows() -> Result[Void]
  text = [
    "album\\one.mp3",
    ".\\Canción\\two.mp3",
    "D:\\Music\\three.mp3",
    "\\\\server\\share\\four.mp3",
    "\\Music\\five.mp3",
    "file:///D:/th%C3%A9%20%23.wav",
    "file://server/share/six.mp3",
    "file://D:/seven.mp3",
    "file://D:\\eight.mp3",
    "D:nine.mp3",
    "https://example.com/ten.mp3",
  ].join("\r\n")

  listed = Playlist.parse(text, "C:/lists", windows: true)
  paths = [
    "C:/lists/album/one.mp3", "C:/lists/Canción/two.mp3", "D:/Music/three.mp3", "//server/share/four.mp3",
    "C:/Music/five.mp3", "D:/thé #.wav", "//server/share/six.mp3", "D:/seven.mp3", "D:/eight.mp3",
  ]

  try Test.eq(listed.paths, paths)
  try Test.eq(listed.left_out, 2)
  shared = Playlist.parse("\\Music\\a.mp3", "//server/share/lists", windows: true)
  try Test.eq(shared.paths, ["//server/share/Music/a.mp3"])
  Test.eq(Playlist.parse(Playlist.text(paths, "C:/lists"), "C:/lists", windows: true).paths, paths)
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

def test_a_save_touches_no_other_file() -> Result[Void]
  folder = try Path.resolve("_build/saves")
  _ = File.chmod(folder, 0o700)
  try Path.remove(folder)
  try Dir.mkdir("#{folder}/mine.m3u8.part")
  try Dir.mkdir("#{folder}/folder.m3u8")
  try File.write_text("#{folder}/mine.m3u8.part/a.mp3", "music")
  paths = (0...10_000).to_a.map { |n|
    "/a folder with a long name, as the ones of music often have, #{n}/an album with a name/and a long title too.mp3"
  }

  mine = try Disk.save("#{folder}/mine", paths)
  try Test.eq(Disk.found([mine]).tracks.size, 10_000)
  try Test.assert(not Disk.save("#{folder}/folder.m3u8", paths).ok?, "it saves over a folder")
  try Test.eq(try Dir.list(folder), ["folder.m3u8", "mine.m3u8", "mine.m3u8.part"])
  try Test.eq(try File.read_text("#{folder}/mine.m3u8.part/a.mp3"), "music")

  try File.chmod(folder, 0o500)
  again = Disk.save(mine, ["/b.mp3"])
  try File.chmod(folder, 0o700)
  # Root writes in that folder all the same.
  Test.assert(again.ok? or Disk.found([mine]).tracks.size == 10_000, "the old list is gone")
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
  # A link to a file is music, and one to a folder is not.
  try File.symlink("../b.mp3", "#{folder}/Z/link.mp3")
  try File.symlink("One", "#{folder}/Z/link.wav")
  try File.chmod(closed, 0o000)
  # Root reads that folder all the same.
  root = Dir.list(closed).ok?
  found = Disk.found([folder])
  one = Disk.opened("#{folder}/A/2.mp3")
  try File.chmod(closed, 0o700)
  ours = found.tracks.map { |track| track.path }.select { |path| not path.include?("/Closed/") }
  sorted = ["b.mp3", "A/1.mp3", "A/2.mp3", "A/Live.mp3/1.wav", "Z/9.mp3", "Z/link.mp3", "Z/One/1.flac"]
  try Test.eq(ours, sorted.map { |name| "#{folder}/#{name}" })
  try Test.eq(found.closed == 0, root)
  # A file comes with those of its own folder.
  Test.eq([one.tracks.size, one.start], [2, 1])
end
