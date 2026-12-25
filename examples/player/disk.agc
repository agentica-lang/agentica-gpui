## What the player reads from the disk and writes to it.

import {Found, Track} from "model"
import Model from "model"
import Playlist from "playlist"

## The music of files, folders and lists, in order. What is no music is left out, and said.
def found(paths: List[String]) -> Found
  tracks: List[Track] = []
  left_out = 0
  problem = ""
  for path in paths
    case read(path)
      ok(more) ->
        tracks = tracks + more.tracks
        left_out += more.left_out
      error(e) -> problem = "#{name(path)} cannot be read: #{e.message}"
    end
  end

  Found(tracks: tracks, left_out: left_out, problem: problem)
end

## What the program is started with: as `found`, but a file comes with the rest of its folder, and starts.
def opened(path: String) -> Found
  return found([path]) if not Playlist.music?(path)

  around = found([Playlist.folder_of(path)])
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

def written(part: String, path: String, text: String) -> Result[Void]
  try File.write_text(part, text)
  Path.replace(part, path)
end

def read(path: String) -> Result[Found]
  info = try File.stat(path)
  if info.kind == "directory"
    folder = path.split("/").select { |part| part != "" }.map { |part| "/#{part}" }.join("")
    return ok(Found(tracks: Model.tracks((try Dir.list(path)).map { |name| "#{folder}/#{name}" })))
  end

  return ok(Found(tracks: Model.tracks([path]))) if Playlist.music?(path)
  return ok(Found(left_out: 1)) if not Playlist.list?(path)

  listed = Playlist.parse(try File.read_text(path), Playlist.folder_of(path))
  tracks = Model.tracks(listed.paths).map { |track| track.with(missing: not File.stat(track.path).ok?) }
  ok(Found(tracks: tracks, left_out: listed.left_out))
end
