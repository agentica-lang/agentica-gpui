"""The archives of a release: `pack` makes the one of this system, `manifest` names three of them in agentica.toml, and
`locks` checks that `agentica update` changed nothing else."""

import argparse
import gzip
import hashlib
import json
import pathlib
import platform
import re
import subprocess
import sys
import tarfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
# FTL.TXT is the license of FreeType.
LICENSE = re.compile(r"licen[cs]e|copying|notice|copyright|unlicense|ftl\.txt$", re.IGNORECASE)
CODE = {".rs", ".c", ".h"}
LOCKS = ["agentica.lock", "examples/player/agentica.lock"]
# The key of agentica.toml, the target and the library. It has one key for macOS, which is Apple silicon.
PUBLISHED = [
    ("linux", "linux-x86_64", "libgpui_window.so"),
    ("macos", "macos-arm64", "libgpui_window.dylib"),
    ("windows", "windows-x86_64", "gpui_window.dll"),
]
MIT = """Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated \
documentation files (the "Software"), to deal in the Software without restriction, including without limitation the \
rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit \
persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the \
Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE \
WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR \
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR \
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
"""


def target():
    system = {"Linux": "linux", "Darwin": "macos", "Windows": "windows"}[platform.system()]
    machine = platform.machine().lower()
    return f"{system}-{ {'amd64': 'x86_64', 'aarch64': 'arm64'}.get(machine, machine) }"


def archive_name(name):
    return f"gpui_window-{name}.tar.gz"


def output(*command):
    # In rust/, where rustup finds the toolchain of the package.
    return subprocess.run(command, cwd=ROOT / "rust", stdout=subprocess.PIPE, check=True).stdout.decode()


def linked_crates():
    """The crates that are in the library: not the ones that only build or test it, nor the macros of the compiler."""
    host = re.search(r"^host: (\S+)$", output("rustc", "-vV"), re.MULTILINE)[1]
    found = json.loads(output("cargo", "metadata", "--format-version", "1", "--locked", "--filter-platform", host))
    macros = {crate["id"] for crate in found["packages"] if any("proc-macro" in made["kind"] for made in crate["targets"])}
    needs = {node["id"]: [need["pkg"] for need in node["deps"] if need["pkg"] not in macros
                          and any(kind["kind"] is None for kind in need["dep_kinds"])]
             for node in found["resolve"]["nodes"]}
    linked, waiting = set(), [found["resolve"]["root"]]
    while waiting:
        crate = waiting.pop()
        if crate not in linked:
            linked.add(crate)
            waiting += needs[crate]
    return sorted((crate for crate in found["packages"] if crate["id"] in linked), key=lambda crate: crate["id"])


def is_license(path):
    """Whether the file of a crate has a license by its name, or by a folder such as LICENSES."""
    named = LICENSE.match(path.name) or any(part.upper().startswith("LICENSE") for part in path.parts[:-1])
    return named and path.suffix not in CODE and path.parts[0] != "target" and "tests" not in path.parts


def license_texts(crate):
    folder = pathlib.Path(crate["manifest_path"]).parent
    texts = [file.read_text("utf-8", "replace") for file in sorted(folder.rglob("*"))
             if is_license(file.relative_to(folder)) and file.is_file()]
    if texts:
        return texts
    if "Apache-2.0" in (crate["license"] or ""):
        return [(ROOT / "LICENSE").read_text("utf-8")]
    if crate["license"] == "MIT":
        return [MIT]
    sys.exit(f"{crate['name']} has no text of its license, {crate['license']}")


def notices():
    """Every crate, and each text of a license once, with the crates that carry it."""
    crates, carriers = [], {}
    for crate in linked_crates():
        name = f"{crate['name']} {crate['version']}"
        source = f"https://crates.io/crates/{crate['name']}/{crate['version']}" if crate["source"] else crate["repository"]
        crates.append(", ".join(filter(None, [name, crate["license"], *crate["authors"], source])))
        for text in license_texts(crate):
            carriers.setdefault(text.strip(), []).append(name)
    parts = ["The library has the code of these crates, with their authors and their source:", "\n".join(crates)]
    for text, names in carriers.items():
        parts += ["=" * 80, ", ".join(names), text]
    return "\n\n".join(parts) + "\n"


def pack(folder):
    library = next(file for file in (ROOT / "native").iterdir() if file.name in {row[2] for row in PUBLISHED})
    folder.mkdir(parents=True, exist_ok=True)
    listed = folder / "NOTICES.txt"
    listed.write_text(notices(), "utf-8", newline="\n")
    standard = pathlib.Path(output("rustc", "--print", "sysroot").strip()) / "share/doc/rust/COPYRIGHT-library.html"
    path = folder / archive_name(target())
    with gzip.GzipFile(path, "wb", mtime=0) as packed, tarfile.open(fileobj=packed, mode="w", format=tarfile.USTAR_FORMAT) as tar:
        for file, name in [(library, library.name), (ROOT / "LICENSE", "LICENSE"),
                           (ROOT / "THIRD_PARTY.md", "THIRD_PARTY.md"), (listed, listed.name),
                           (standard, "NOTICES-rust-library.html")]:
            entry = tarfile.TarInfo(name)
            entry.size = file.stat().st_size
            with file.open("rb") as data:
                tar.addfile(entry, data)
    listed.unlink()
    print(f"{path.name}: {path.stat().st_size:,} bytes, with {library.name}: {library.stat().st_size:,} bytes")


def manifest(text, url, archives):
    """The text of agentica.toml with a download at `url` in the row of each system whose archive is in `archives`."""
    for system, name, library in PUBLISHED:
        archive = archives / archive_name(name)
        if archive.exists():
            sha256 = hashlib.sha256(archive.read_bytes()).hexdigest()
            row = f'{system} = {{ url = "{url}/{archive.name}", sha256 = "{sha256}", member = "{library}" }}'
            text, count = re.subn(rf"^{system} = \{{ .*$", row, text, flags=re.MULTILINE)
            if count != 1:
                sys.exit(f"agentica.toml has no row for {system}")
    return text


def check_locks():
    """`agentica update` may also move a package, which is not the work of a release."""
    for lock in LOCKS:
        before = subprocess.run(["git", "show", f"HEAD:{lock}"], cwd=ROOT, stdout=subprocess.PIPE, check=True).stdout.decode()
        packages = [text.partition("[[native-artifact]]")[0].strip() for text in (before, (ROOT / lock).read_text("utf-8"))]
        if packages[0] != packages[1]:
            sys.exit(f"a package changed in {lock}: do that in a PR first")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("pack").add_argument("folder", type=pathlib.Path)
    commands.add_parser("locks")
    naming = commands.add_parser("manifest")
    naming.add_argument("url")
    naming.add_argument("archives", type=pathlib.Path)
    given = parser.parse_args()
    if given.command == "pack":
        return pack(given.folder)
    if given.command == "locks":
        return check_locks()
    missing = [name for _, name, _ in PUBLISHED if not (given.archives / archive_name(name)).exists()]
    if missing:
        sys.exit(f"no archive for {', '.join(missing)}")
    file = ROOT / "agentica.toml"
    file.write_text(manifest(file.read_text("utf-8"), given.url, given.archives), "utf-8", newline="\n")


if __name__ == "__main__":
    main()
