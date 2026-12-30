## What the player reads from the disk and writes to it.

import {Found, Track} from "model"
import Model from "model"
import Playlist from "playlist"

# For a disk with many files and little music.
MOST_NAMES = 50_000

struct Walk
  paths: List[String] = []
  names: Int = 0
  left_out: Int = 0
  closed: Int = 0
end

## The music of files, lists and folders, with the folders in them, in order. What is no music is left out, and said.
def found(paths: List[String]) -> Found = gathered(paths, true)

## What the program is started with: as `found`, but a file comes with the rest of its own folder, and starts.
def opened(path: String) -> Found
  return found([path]) if not Playlist.music?(path)

  around = gathered(["#{Playlist.folder_of(path)}/"], false)
  case around.tracks.find_index { |track| track.path == path }
    some(index) if index < Playlist.MOST_TRACKS -> around.with(start: index)
    _ -> found([path])
  end
end

## Writes the list, and gives its path: with the ending `.m3u8` when it has none.
def save(chosen: String, paths: List[String]) -> Result[String]
  path = chosen
  if not Playlist.list?(chosen)
    path = "#{chosen}.m3u8"
    # The dialog asked about the other name.
    return error("#{name(path)} is there already") if File.lstat(path).ok?
  end

  fresh = not File.lstat(path).ok?
  # Makes the file, and leaves one that is there as it is.
  try File.open(path, "append") do |_| ok() end

  case File.replace(path, Playlist.text(paths, Playlist.folder_of(path)).bytes)
    ok(_) -> ok(path)
    error(e) ->
      if fresh
        _ = Path.remove(path)
      end

      error(e)
  end
end

private

def windows?() -> Bool = System.os() == "windows"

def name(path: String) -> String = path.split("/").last

def gathered(paths: List[String], deep: Bool) -> Found
  all = Found()
  for path in paths
    break if all.cut

    case read(path, deep)
      ok(more) ->
        all = all.with(
          tracks: all.tracks + more.tracks,
          left_out: all.left_out + more.left_out,
          closed: all.closed + more.closed,
          cut: more.cut or all.tracks.size + more.tracks.size > Playlist.MOST_TRACKS,
        )
      error(e) -> all = all.with(problem: "#{name(path)} cannot be read: #{e.message}")
    end
  end

  all
end

# Also through a link.
def file?(path: String) -> Bool
  case File.stat(path)
    ok(info) -> info.kind == "file"
    error(_) -> false
  end
end

def full?(walk: Walk) -> Bool = walk.paths.size > Playlist.MOST_TRACKS or walk.names > MOST_NAMES

# The files of a folder, and then its folders. Links to folders are not followed, for they may loop.
def walked(folder: String, names: List[String], deep: Bool, before: Walk) -> Walk
  walk = before
  folders: List[String] = []
  for name in names
    break if full?(walk)
    next if name.start_with?(".")

    walk = walk.with(names: walk.names + 1)
    path = "#{folder}/#{name}"
    case File.lstat(path)
      ok(info) if info.kind == "directory" -> folders = folders.push(path)
      ok(info) if Playlist.music?(path) and (info.kind == "file" or file?(path)) ->
        walk = walk.with(paths: walk.paths.push(path))
      ok(_) -> nil
      # Such as a name that is not UTF-8.
      error(_) -> walk = walk.with(left_out: walk.left_out + 1)
    end
  end

  return walk if not deep

  for path in folders
    break if full?(walk)

    case Dir.list(path)
      ok(inside) -> walk = walked(path, inside, deep, walk)
      error(_) -> walk = walk.with(closed: walk.closed + 1)
    end
  end

  walk
end

# With no `/` at its end, nor two of them together but before a server of Windows.
def plain(path: String) -> String
  parts = path.split("/").select { |part| part != "" }
  return parts.join("/") if Playlist.drive?(path)

  whole = parts.map { |part| "/#{part}" }.join("")
  return "/#{whole}" if windows?() and path.start_with?("//")

  whole
end

def read(path: String, deep: Bool) -> Result[Found]
  info = try File.stat(path)
  if info.kind == "directory"
    walk = walked(plain(path), try Dir.list(path), deep, Walk())
    return ok(Found(tracks: Model.tracks(walk.paths), left_out: walk.left_out, closed: walk.closed, cut: full?(walk)))
  end

  return ok(Found(left_out: 1)) if info.kind != "file" or not (Playlist.music?(path) or Playlist.list?(path))
  return ok(Found(tracks: Model.tracks([path]))) if Playlist.music?(path)

  # As much as `File.replace` writes.
  listed = Playlist.parse(try (try File.binread(path)).decode("utf-8"), Playlist.folder_of(path), windows?())
  tracks: List[Track] = []
  left_out = listed.left_out
  for track in Model.tracks(listed.paths)
    case File.stat(track.path)
      ok(to) if to.kind == "file" -> tracks = tracks.push(track)
      ok(_) -> left_out += 1
      error(_) -> tracks = tracks.push(track.with(missing: true))
    end
  end

  ok(Found(tracks: tracks, left_out: left_out, cut: listed.paths.size > Playlist.MOST_TRACKS))
end
