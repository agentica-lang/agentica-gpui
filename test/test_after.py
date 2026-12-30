"""What a program does after its window: it goes on, and its exit status is its own. On Linux run it with test/hidden.sh.

On macOS and Windows the windows are real ones, on the screen."""

import json
import os
import pathlib
import subprocess
import sys
import tempfile
import threading
import time
import unittest

if sys.platform == "darwin":
    import mac as screen
elif sys.platform == "win32":
    import windows as screen
else:
    screen = None

ROOT = pathlib.Path(__file__).resolve().parent.parent
PICTURES = pathlib.Path(os.environ.get("PICTURES", tempfile.gettempdir()))
AGENTICA = os.environ.get("AGENTICA", "agentica")
AFTER = [AGENTICA, str(ROOT / "test/fixtures/after.agc")]
# Of the pixels of a window.
LEAST = 20_000


def setUpModule():
    if screen:
        screen.describe()


class AfterTest(unittest.TestCase):
    def test_the_program_goes_on_and_gives_its_status(self):
        # "the loop ended" is a second `main def` that came back. On macOS, for `task`, it means that the loop of the
        # window has ended, as the main thread runs one at a time. The others, Linux and Windows may have no loop then.
        for case, said in [("size", "no window: a window cannot be 0 by 300\nthe loop ended\n"), ("quit", "ok(2)\n"),
                           ("task", "ok(2)\nthe loop ended\n"), ("cancel", "the loop ended\n")]:
            with self.subTest(case):
                with subprocess.Popen([*AFTER, case], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                      stderr=subprocess.PIPE, text=True) as process:
                    try:
                        told, errors = process.communicate(timeout=60)
                    except subprocess.TimeoutExpired:
                        where = screen.doing(process.pid) if screen else ""
                        process.kill()
                        self.fail(f"{case} does not end: {where}")
                self.assertEqual((process.returncode, told, errors), (3, f"{said}after\n", ""))


def red(pixel):
    return pixel[2] > 200 and pixel[0] < 90 and pixel[1] < 90


def green(pixel):
    return pixel[1] > 200 and pixel[0] < 90 and pixel[2] < 140


@unittest.skipUnless(screen, "the screen of macOS and Windows")
class ScreenTest(unittest.TestCase):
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
            if process.poll() is not None:
                self.fail(f"the program ended before: {what}\n{process.communicate()}")
            if time.monotonic() > end:
                windows = json.dumps(screen.windows(process.pid), indent=1)
                self.fail(f"no {what}, with the windows {windows}\n{screen.doing(process.pid)}")
            time.sleep(0.3)
        self.assertIsNone(process.poll(), f"the program ended before: {what}")

    def pixels(self, name, color):
        """How many of the screen have the color, which gets (blue, green, red)."""
        PICTURES.mkdir(parents=True, exist_ok=True)
        return sum(map(color, screen.capture(PICTURES / f"{name}.png")))

    def shows(self, process, name, color):
        self.wait_for(process, "window", lambda: self.pixels(name, color) >= LEAST)

    def end_app(self, process):
        process.stdin.write("\n")
        process.stdin.flush()

    def goes_on(self, process, name, said):
        """The loop has ended and its window has left the screen, while the program waits for its input to end.

        Only the loop takes a window off the screen, and only when it has returned does another `main def` run."""
        lines = []
        while lines[-1:] not in (["after\n"], [""]):
            lines.append(process.stdout.readline())
        self.assertEqual("".join(lines), f"{said}the loop ended\nafter\n")
        # The picture is from after the last window left.
        self.wait_for(process, "empty screen", lambda: not screen.windows(process.pid) and
                      self.pixels(f"{name}-after", red) < LEAST and not screen.windows(process.pid))
        _, errors = process.communicate(timeout=30)
        self.assertEqual((process.returncode, errors), (3, ""))

    def test_the_user_ends_the_app_and_not_the_program(self):
        for name, end in screen.ENDS.items():
            with self.subTest(name):
                process = self.start(*AFTER, "wait")
                self.shows(process, name, red)
                end(process.pid)
                self.goes_on(process, name, "ok(0)\n")

    def test_the_window_goes_with_the_task_that_opened_it(self):
        process = self.start(*AFTER, "task")
        self.shows(process, "task", red)
        self.end_app(process)
        self.goes_on(process, "task", "ok(2)\n")

    def test_an_open_dialog_goes_with_the_window(self):
        process = self.start(*AFTER, "dialog")
        self.wait_for(process, "dialog", lambda: len(screen.windows(process.pid)) > 1)
        self.pixels("dialog", red)
        self.end_app(process)
        self.goes_on(process, "dialog", "ok(2)\n")

    def test_a_dialog_that_comes_as_the_window_goes_does_not_stay(self):
        process = self.start(*AFTER, "asked")
        self.shows(process, "asked", red)
        self.end_app(process)
        self.goes_on(process, "asked", "ok(2)\n")

    def test_a_tree_at_the_depth_limit_draws_in_half_of_the_stack(self):
        process = self.start(*screen.HALF_STACK, AGENTICA, str(ROOT / "test/fixtures/deep.agc"))
        self.shows(process, "deep", green)
        list(screen.ENDS.values())[-1](process.pid)
        said, errors = process.communicate(timeout=30)
        self.assertEqual((process.returncode, said, errors), (0, "ok(0)\n", ""))


if __name__ == "__main__":
    unittest.main()
