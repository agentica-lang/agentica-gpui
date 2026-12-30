"""What a program does after its window: it goes on, and its exit status is its own. On Linux run it with test/hidden.sh.

On macOS the windows are real ones, on the screen."""

import os
import pathlib
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRATCH = pathlib.Path(tempfile.gettempdir())
PICTURES = pathlib.Path(os.environ.get("PICTURES", SCRATCH))
AGENTICA = os.environ.get("AGENTICA", "agentica")
AFTER = [AGENTICA, str(ROOT / "test/fixtures/after.agc")]


class AfterTest(unittest.TestCase):
    def test_the_program_goes_on_and_gives_its_status(self):
        for case, said in [("size", "no window: a window cannot be 0 by 300\n"), ("quit", "ok(20)\n"),
                           ("task", "open\n"), ("cancel", "")]:
            with self.subTest(case):
                ran = subprocess.run([*AFTER, case], capture_output=True, text=True, timeout=60)
                self.assertEqual((ran.returncode, ran.stdout, ran.stderr), (3, f"{said}after\n", ""))


@unittest.skipUnless(sys.platform == "darwin", "the screen of macOS")
class MacTest(unittest.TestCase):
    def start(self, *command):
        process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.addCleanup(process.communicate)
        self.addCleanup(process.kill)
        return process

    def screen(self, name):
        """The pixels of the screen, as (blue, green, red)."""
        PICTURES.mkdir(parents=True, exist_ok=True)
        picture, plain = PICTURES / f"{name}.png", SCRATCH / "gpui-screen.bmp"
        subprocess.run(["screencapture", "-x", str(picture)], check=True, timeout=60)
        subprocess.run(["sips", "-s", "format", "bmp", str(picture), "--out", str(plain)], check=True, timeout=60,
                       stdout=subprocess.DEVNULL)
        data = plain.read_bytes()
        start, bits = int.from_bytes(data[10:14], "little"), int.from_bytes(data[28:30], "little")
        return zip(*(data[start + at::bits // 8] for at in range(3)))

    def shows(self, process, name, is_there, least):
        """Waits until so many pixels of the screen are the ones of the window."""
        end = time.monotonic() + 60
        while time.monotonic() < end:
            self.assertIsNone(process.poll(), "the program ended with no window")
            if sum(map(is_there, self.screen(name))) >= least:
                return
            time.sleep(0.5)
        self.fail(f"nothing of the window on the screen: see {name}.png")

    def script(self, *args):
        ran = subprocess.run(["osascript", *args], capture_output=True, text=True, timeout=60)
        self.assertEqual(ran.returncode, 0, ran.stderr)
        return ran.stdout.strip()

    def quit(self, process):
        """What the Dock does."""
        app = f"$.NSRunningApplication.runningApplicationWithProcessIdentifier({process.pid})"
        self.assertEqual(self.script("-l", "JavaScript", "-e", f"ObjC.import('AppKit'); {app}.terminate"), "true")

    def close(self, process):
        """What the user does with the red button."""
        self.script("-e", f'tell application "System Events" to tell (first process whose unix id is {process.pid}) '
                          'to click (first button of window 1 whose subrole is "AXCloseButton")')

    def test_the_user_ends_the_app_and_not_the_program(self):
        red = lambda pixel: pixel[2] > 200 and pixel[0] < 90 and pixel[1] < 90
        for name, end in [("closed", self.close), ("quit", self.quit)]:
            with self.subTest(name):
                process = self.start(*AFTER, "wait")
                self.shows(process, name, red, 20_000)
                end(process)
                said, errors = process.communicate(timeout=30)
                self.assertEqual((process.returncode, said, errors), (3, "ok(0)\nafter\n", ""))

    def test_a_tree_at_the_depth_limit_draws_in_half_of_the_stack(self):
        limited = 'ulimit -s 4096 && exec "$@"'
        process = self.start("sh", "-c", limited, "sh", AGENTICA, str(ROOT / "test/fixtures/deep.agc"))
        self.shows(process, "deep", lambda pixel: min(pixel) > 250, 50_000)
        self.quit(process)
        said, errors = process.communicate(timeout=30)
        self.assertEqual((process.returncode, said, errors), (0, "ok(0)\n", ""))


if __name__ == "__main__":
    unittest.main()
