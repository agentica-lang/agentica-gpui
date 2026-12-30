"""What a user does: an app in an empty folder adds the package, gets the library of its system and opens a window.

Git serves this checkout in place of GitHub, where only `ui` comes from. While agentica.toml names files of native/, the archive of `make pack` in
dist/ is served in place of a release. When it names a release, the library comes from there."""

import functools
import http.server
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest

from test_after import LEAST, PICTURES, red, screen

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import release  # noqa: E402

AGENTICA = shutil.which(os.environ.get("AGENTICA", "agentica"))
OWNER = "https://github.com/agentica-lang/"
TAG = "99.0.0"
RUST = ["cargo", "rustc", "rustup"]


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


def capture(picture):
    if screen:
        return screen.capture(picture)
    from display import Display, save
    pixels = Display().pixels(1000, 900)
    save(pixels, 1000, picture)
    return zip(pixels[2::3], pixels[1::3], pixels[0::3])


@unittest.skipUnless(release.target() in [row[1] for row in release.PUBLISHED], "no library is published for this system")
class InstallTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name).resolve()
        no_rust = self.folder / "no-rust"
        no_rust.mkdir()
        for tool in RUST:
            for name, text in [(tool, "#!/bin/sh\nexit 99\n"), (f"{tool}.bat", "@exit /b 99\r\n")]:
                (no_rust / name).write_text(text, "utf-8", newline="")
                (no_rust / name).chmod(0o755)
        # With an empty RUSTUP_HOME the commands of rustup have no toolchain, where Windows passes over the .bat files.
        self.env = {**os.environ, "PATH": f"{no_rust}{os.pathsep}{os.environ['PATH']}", "RUSTUP_HOME": str(no_rust),
                    "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": str(self.folder / "gitconfig")}
        self.use_cache("cache")

    def use_cache(self, name):
        folder = self.folder / name
        folder.mkdir()
        # Agentica reads the second one on Windows.
        self.env.update(XDG_CACHE_HOME=str(folder), LOCALAPPDATA=str(folder))

    def run_in(self, folder, *command):
        done = subprocess.run(command, cwd=folder, env=self.env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, text=True, timeout=120)
        self.assertEqual(done.returncode, 0, f"{command}\n{done.stdout}\n{done.stderr}")
        return done.stdout

    def serve(self, folder):
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=folder))
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        return f"http://127.0.0.1:{server.server_port}"

    def publish(self):
        """This checkout as the repository of the package, with one commit and the tag."""
        package = self.folder / "remotes" / "agentica-gpui"
        for name in self.run_in(ROOT, "git", "ls-files", "-z").split("\0")[:-1]:
            (package / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / name, package / name)
        manifest = package / "agentica.toml"
        text = manifest.read_text("utf-8")
        if "url = " not in text.partition("[native.")[2]:
            archive = ROOT / "dist" / release.archive_name(release.target())
            self.assertTrue(archive.exists(), "run `make pack` first")
            manifest.write_text(release.manifest(text, self.serve(archive.parent), archive.parent), "utf-8", newline="\n")
        (self.folder / "gitconfig").write_text(
            f'[url "{package.parent.as_uri()}/agentica-gpui"]\n\tinsteadOf = {OWNER}agentica-gpui\n', "utf-8")
        self.run_in(package, "git", "init", "-q")
        self.run_in(package, "git", "add", ".")
        self.run_in(package, "git", "-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "-qm", TAG)
        self.run_in(package, "git", "tag", TAG)

    def test_an_app_with_no_rust_installs_the_package_and_opens_a_window(self):
        self.publish()
        app = self.folder / "app"
        app.mkdir()
        (app / "agentica.toml").write_text('name = "app"\n', "utf-8")
        source = (ROOT / "test/fixtures/installed.agc").read_text("utf-8")
        (app / "app.agc").write_text(source.replace('"../../src/gpui"', '"pkg/gpui/gpui"'), "utf-8", newline="\n")
        self.run_in(app, AGENTICA, "add", "ui", f"{OWNER}packages", "--tag", "ui-0.3.0", "--subdir", "ui")
        self.run_in(app, AGENTICA, "add", "gpui", f"{OWNER}agentica-gpui", "--tag", TAG)
        # The next machine has the files of the app, and nothing in its cache.
        clone = self.folder / "clone"
        shutil.copytree(app, clone, ignore=shutil.ignore_patterns("deps", "_build"))
        self.use_cache("other-cache")
        self.run_in(clone, AGENTICA, "install")
        self.assertFalse((clone / "deps/gpui/native").exists())
        self.assertEqual(self.use(clone), "ok(2)\n")

    def red_pixels(self):
        return sum(map(red, capture(PICTURES / "installed.png")))

    def use(self, app):
        """Runs the app until its red page is on the screen, and gives what it printed."""
        PICTURES.mkdir(parents=True, exist_ok=True)
        log = PICTURES / "installed.log"
        seen = self.red_pixels()
        self.assertLess(seen, LEAST, "the screen is red before the app starts")
        with subprocess.Popen([AGENTICA, "app.agc"], cwd=app, env={**self.env, "GPUI_LOG": str(log)}, text=True,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
            try:
                end = time.monotonic() + 60
                while (seen := self.red_pixels()) < LEAST:
                    self.assertIsNone(process.poll(), "the app ended before its window was drawn")
                    self.assertLess(time.monotonic(), end, "the window is empty")
                    time.sleep(0.3)
                told, errors = process.communicate("\n", timeout=30)
            except Exception as why:
                process.kill()
                said = log.read_text("utf-8") if log.exists() else "nothing"
                self.fail(f"{why}\n{seen} red pixels\n{process.communicate()}\nGPUI said {said}")
        self.assertEqual((process.returncode, errors), (0, ""))
        return told


if __name__ == "__main__":
    unittest.main()
