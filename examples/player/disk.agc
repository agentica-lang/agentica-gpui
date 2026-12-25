## What the player reads from the disk and writes to it.

import {Found, Track} from "model"
import Model from "model"
import Playlist from "playlist"

# For a disk with many files and little music.
MOST_NAMES = 50_000

struct Walk
  paths: List[String] = []
  names: Int = 0
  closed: Int = 0
end

## The music of files, lists and folders, with the folders in them, in order. What is no music is left out, and said.
def found(paths: List[String]) -> Found = gathered(paths, true)

## What the program is started with: as `found`, but a file comes with the rest of its own folder, and starts.
def opened(path: String) -> Found
  return found([path]) if not Playlist.music?(path)

  around = gathered([Playlist.folder_of(path)], false)
  case around.tracks.find_index { |track| track.path == path }
    some(index) -> around.with(start: index)
    none -> found([path])
  end
end

## Writes the list, and gives its path: with the ending `.m3u8` when it has none.
def save(chosen: String, paths: List[String]) -> Result[String]
  path = chosen
  if not Playlist.list?(chosen)
    path = "#{chosen}.m3u8"
    # The dialog asked about the other name.
    return error("#{name(path)} is there already") if File.stat(path).ok?
  end

  part = "#{path}.part"
  case written(part, path, Playlist.text(paths, Playlist.folder_of(path)))
    ok(_) -> ok(path)
    error(e) ->
      _ = Path.remove(part)
      error(e)
  end
end

private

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
          cut: more.cut or all.tracks.size + more.tracks.size > Model.MOST_TRACKS,
        )
      error(e) -> all = all.with(problem: "#{name(path)} cannot be read: #{e.message}")
    end
  end

  all
end

def full?(walk: Walk) -> Bool = walk.paths.size > Model.MOST_TRACKS or walk.names > MOST_NAMES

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
      ok(_) if Playlist.music?(path) -> walk = walk.with(paths: walk.paths.push(path))
      _ -> nil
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

def written(part: String, path: String, text: String) -> Result[Void]
  try File.write_text(part, text)
  Path.replace(part, path)
end

def read(path: String, deep: Bool) -> Result[Found]
  info = try File.stat(path)
  if info.kind == "directory"
    folder = path.split("/").select { |part| part != "" }.map { |part| "/#{part}" }.join("")
    walk = walked(folder, try Dir.list(path), deep, Walk())
    return ok(Found(tracks: Model.tracks(walk.paths), closed: walk.closed, cut: full?(walk)))
  end

  return ok(Found(tracks: Model.tracks([path]))) if Playlist.music?(path)
  return ok(Found(left_out: 1)) if not Playlist.list?(path)

  listed = Playlist.parse(try File.read_text(path), Playlist.folder_of(path))
  tracks = Model.tracks(listed.paths).map { |track| track.with(missing: not File.stat(track.path).ok?) }
  ok(Found(tracks: tracks, left_out: listed.left_out))
end
