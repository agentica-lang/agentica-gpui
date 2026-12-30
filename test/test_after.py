"""What a program does after its window: it goes on, and its exit status is its own. On Linux run it with test/hidden.sh.

On macOS the windows are real ones, on the screen."""

import json
import os
import pathlib
import subprocess
import sys
import tempfile
import threading
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRATCH = pathlib.Path(tempfile.gettempdir())
PICTURES = pathlib.Path(os.environ.get("PICTURES", SCRATCH))
AGENTICA = os.environ.get("AGENTICA", "agentica")
AFTER = [AGENTICA, str(ROOT / "test/fixtures/after.agc")]
# Of the pixels of a window.
LEAST = 20_000


def setUpModule():
    if sys.platform == "darwin":
        subprocess.run(["system_profiler", "SPDisplaysDataType"], stdout=sys.stderr, timeout=60)


def doing(process):
    """Where the threads of a program on macOS are, the main one first."""
    if sys.platform != "darwin":
        return ""
    sampled = subprocess.run(["sample", str(process.pid), "2", "-file", "/dev/stdout"], capture_output=True, text=True,
                             timeout=60)
    return "\n".join((sampled.stdout + sampled.stderr).splitlines()[:150])


class AfterTest(unittest.TestCase):
    def test_the_program_goes_on_and_gives_its_status(self):
        # "the loop ended" is a second `main def` that came back. On macOS, for `task`, it means that the loop of the
        # window has ended, as the main thread runs one at a time. The others and Linux may have no loop then.
        for case, said in [("size", "no window: a window cannot be 0 by 300\nthe loop ended\n"), ("quit", "ok(2)\n"),
                           ("task", "ok(2)\nthe loop ended\n"), ("cancel", "the loop ended\n")]:
            with self.subTest(case):
                with subprocess.Popen([*AFTER, case], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                      stderr=subprocess.PIPE, text=True) as process:
                    try:
                        told, errors = process.communicate(timeout=60)
                    except subprocess.TimeoutExpired:
                        where = doing(process)
                        process.kill()
                        self.fail(f"{case} does not end: {where}")
                self.assertEqual((process.returncode, told, errors), (3, f"{said}after\n", ""))


def red(pixel):
    return pixel[2] > 200 and pixel[0] < 90 and pixel[1] < 90


def green(pixel):
    return pixel[1] > 200 and pixel[0] < 90 and pixel[2] < 140


@unittest.skipUnless(sys.platform == "darwin", "the screen of macOS")
class MacTest(unittest.TestCase):
    def start(self, *command):
        process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   text=True)
        limit = threading.Timer(120, process.kill)
        limit.start()
        self.addCleanup(process.communicate)
        self.addCleanup(process.kill)
        self.addCleanup(limit.cancel)
        return process

    def wait_for(self, process, what, check):
        """Waits while the program runs, so what goes away does not go with the process."""
        end = time.monotonic() + 30
        while not check():
            if time.monotonic() > end:
                windows = json.dumps(self.windows(process), indent=1)
                self.fail(f"no {what}, with the windows {windows}\n{doing(process)}")
            time.sleep(0.3)
        self.assertIsNone(process.poll(), f"the program ended before: {what}")

    def pixels(self, name, color):
        """How many of the screen have the color, which gets (blue, green, red)."""
        PICTURES.mkdir(parents=True, exist_ok=True)
        picture, plain = PICTURES / f"{name}.png", SCRATCH / "gpui-screen.bmp"
        subprocess.run(["screencapture", "-x", str(picture)], check=True, timeout=60)
        subprocess.run(["sips", "-s", "format", "bmp", str(picture), "--out", str(plain)], check=True, timeout=60,
                       stdout=subprocess.DEVNULL)
        data = plain.read_bytes()
        start, bits = int.from_bytes(data[10:14], "little"), int.from_bytes(data[28:30], "little")
        return sum(map(color, zip(*(data[start + at::bits // 8] for at in range(3)))))

    def shows(self, process, name, color):
        self.wait_for(process, "window", lambda: self.pixels(name, color) >= LEAST)

    def script(self, *args):
        ran = subprocess.run(["osascript", *args], capture_output=True, text=True, timeout=60)
        self.assertEqual(ran.returncode, 0, ran.stderr)
        return ran.stdout.strip()

    def windows(self, process):
        """The windows of the program that the system has on the screen."""
        listed = "ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)))"
        own = f"{listed}.filter(window => window.kCGWindowOwnerPID == {process.pid})"
        return json.loads(self.script("-l", "JavaScript", "-e", f"ObjC.import('CoreGraphics'); JSON.stringify({own})"))

    def end_app(self, process):
        process.stdin.write("\n")
        process.stdin.flush()

    def quit(self, process):
        """What the Dock does."""
        app = f"$.NSRunningApplication.runningApplicationWithProcessIdentifier({process.pid})"
        self.assertEqual(self.script("-l", "JavaScript", "-e", f"ObjC.import('AppKit'); {app}.terminate"), "true")

    def close(self, process):
        """What the user does with the red button."""
        self.script("-e", f'tell application "System Events" to tell (first process whose unix id is {process.pid}) '
                          'to click (first button of window 1 whose subrole is "AXCloseButton")')

    def goes_on(self, process, name, said):
        """The loop has ended and its window has left the screen, while the program waits for its input to end.

        Only the loop takes a window off the screen, and only when it has returned does another `main def` run."""
        lines = []
        while lines[-1:] not in (["after\n"], [""]):
            lines.append(process.stdout.readline())
        self.assertEqual("".join(lines), f"{said}the loop ended\nafter\n")
        self.wait_for(process, "empty screen",
                      lambda: self.pixels(f"{name}-after", red) < LEAST and not self.windows(process))
        _, errors = process.communicate(timeout=30)
        self.assertEqual((process.returncode, errors), (3, ""))

    def test_the_user_ends_the_app_and_not_the_program(self):
        for name, end in [("closed", self.close), ("quit", self.quit)]:
            with self.subTest(name):
                process = self.start(*AFTER, "wait")
                self.shows(process, name, red)
                end(process)
                self.goes_on(process, name, "ok(0)\n")

    def test_the_window_goes_with_the_task_that_opened_it(self):
        process = self.start(*AFTER, "task")
        self.shows(process, "task", red)
        self.end_app(process)
        self.goes_on(process, "task", "ok(2)\n")

    def test_an_open_dialog_goes_with_the_window(self):
        process = self.start(*AFTER, "dialog")
        self.wait_for(process, "dialog", lambda: len(self.windows(process)) > 1)
        self.pixels("dialog", red)
        self.end_app(process)
        self.goes_on(process, "dialog", "ok(2)\n")

    def test_a_dialog_that_comes_as_the_window_goes_does_not_stay(self):
        process = self.start(*AFTER, "asked")
        self.shows(process, "asked", red)
        self.end_app(process)
        self.goes_on(process, "asked", "ok(2)\n")

    def test_a_tree_at_the_depth_limit_draws_in_half_of_the_stack(self):
        limited = 'ulimit -s 4096 && exec "$@"'
        process = self.start("sh", "-c", limited, "sh", AGENTICA, str(ROOT / "test/fixtures/deep.agc"))
        self.shows(process, "deep", green)
        self.quit(process)
        said, errors = process.communicate(timeout=30)
        self.assertEqual((process.returncode, said, errors), (0, "ok(0)\n", ""))


if __name__ == "__main__":
    unittest.main()
