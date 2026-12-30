## The text of an .m3u8 list: UTF-8, a path on each line.

import URI from "std/uri"

FORMATS = [".mp3", ".flac", ".wav"]
LISTS = [".m3u8", ".m3u"]
MOST_TRACKS = 10_000

## `left_out` counts the lines that are no music of this machine: addresses of the network, other lists, and the drives of
## Windows elsewhere.
struct Listed
  paths: List[String]
  left_out: Int
end

def music?(path: String) -> Bool = ends?(path, FORMATS)

def list?(path: String) -> Bool = ends?(path, LISTS)

def folder_of(path: String) -> String = path.split("/").take(path.split("/").size - 1).join("/")

## The folder with a `/` at its end: with none, `C:` is the current folder of that drive and not its root.
def root_of(path: String) -> String = "#{folder_of(path)}/"

## The full paths that a list in `folder` names, in order. It stops one after `MOST_TRACKS`. On `windows` a `\` is a `/`,
## and a path may start with a drive or a server.
def parse(text: String, folder: String, windows: Bool = false) -> Listed
  paths: List[String] = []
  left_out = 0
  for raw in without(String.from_code(0xfeff), text).split("\n")
    break if paths.size > MOST_TRACKS

    line = raw
    if raw.end_with?("\r")
      line = raw.slice(0, raw.length - 1)
    end

    next if line.strip == "" or line.start_with?("#")

    case path(line, folder, windows)
      some(path) if music?(path) -> paths = paths.push(path)
      _ -> left_out += 1
    end
  end

  Listed(paths: paths, left_out: left_out)
end

## A list for a file in `folder`, which `parse` reads back the same. A path under the folder is relative.
def text(paths: List[String], folder: String) -> String
  "#EXTM3U\n" + paths.map { |path| "#{line(path, folder)}\n" }.join("")
end

## Whether it is a full path on a drive of Windows.
def drive?(path: String) -> Bool
  path.length > 2 and not path.start_with?("/") and [":\\", ":/"].include?(path.slice(1, 2))
end

private

def ends?(path: String, endings: List[String]) -> Bool = endings.any? { |ending| path.downcase.end_with?(ending) }

def without(prefix: String, text: String) -> String
  return text if not text.start_with?(prefix)

  text.slice(prefix.length, text.length - prefix.length)
end

def path(written: String, folder: String, windows: Bool) -> Optional[String]
  line = written
  if windows
    line = written.replace("\\", "/")
  end

  if line.downcase.start_with?("file://")
    rest = without("localhost", line.slice(7, line.length - 7))
    if windows and drive?(rest)
      rest = "/#{rest}"
    elsif windows and not rest.start_with?("/")
      rest = "//#{rest}"
    end

    return none if not rest.start_with?("/")

    case URI.decode_uri_component(rest)
      ok(path) if windows and drive?(without("/", path)) -> return some(without("/", path))
      ok(path) -> return some(path)
      error(_) -> return none
    end
  end

  if windows
    return some(line) if drive?(line) or line.start_with?("//")
    # From the current folder of a drive, which nobody knows here.
    return none if line.length > 1 and line.slice(1, 1) == ":"
    return some("#{top(folder)}#{line}") if line.start_with?("/")
  end

  return some(line) if line.start_with?("/")
  return none if line.start_with?("\\\\") or drive?(line)
  return none if line.include?("://") and not line.start_with?(".")
  return some("#{folder}/#{without("./", line)}") if line.include?("/")

  # A relative path that Windows wrote.
  some("#{folder}/#{line.replace("\\", "/")}")
end

# The drive of a folder of Windows, or its server and share.
def top(folder: String) -> String
  return folder.split("/").take(4).join("/") if folder.start_with?("//")

  folder.split("/")[0]
end

def line(path: String, folder: String) -> String
  # No other line can hold these.
  if path.include?("\n") or path.include?("\r")
    return "file://" + path.split("/").map { |part| URI.encode_uri_component(part) }.join("/")
  end

  return path if not path.start_with?("#{folder}/")

  relative = without("#{folder}/", path)
  # These would read as a comment, an address or a path of Windows.
  return "./#{relative}" if relative.start_with?("#") or relative.include?(":") or relative.include?("\\")
  return "./#{relative}" if relative.strip != relative or relative.start_with?("/")

  relative
end
