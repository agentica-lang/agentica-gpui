"""The mouse, the keys and the dialogs of Windows, on the screen."""

import math
import os
import pathlib
import struct
import subprocess
import tempfile
import threading
import time
import unittest
import wave

import windows as screen

ROOT = pathlib.Path(__file__).resolve().parent.parent
PICTURES = pathlib.Path(os.environ.get("PICTURES", tempfile.gettempdir()))
AGENTICA = os.environ.get("AGENTICA", "agentica")


class Program:
    """A program with one window, and what it printed so far."""

    def __init__(self, *args):
        self.process = subprocess.Popen([AGENTICA, *map(str, args)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=subprocess.PIPE, encoding="utf-8")
        self.lines = []
        self.reader = threading.Thread(target=lambda: self.lines.extend(self.process.stdout), daemon=True)
        self.reader.start()
        self.window = None

    def show(self):
        self.wait_for("window", lambda: screen.windows(self.process.pid))
        self.window = screen.windows(self.process.pid)[0]["window"]

    def wait_for(self, what, check, seconds=30):
        end = time.monotonic() + seconds
        while not (found := check()):
            if self.process.poll() is not None:
                raise AssertionError(f"the program ended before: {what}\n{self.lines}\n{self.process.stderr.read()}")
            if time.monotonic() > end:
                self.picture("failed")
                shown = screen.windows(self.process.pid)
                raise AssertionError(f"no {what}\n{self.lines}\n{shown}\n{screen.doing(self.process.pid)}")
            time.sleep(0.1)
        return found

    def part(self, *box):
        return screen.part(self.window, *box)

    def colors(self, *box):
        return len(set(self.part(*box)))

    def picture(self, name):
        PICTURES.mkdir(parents=True, exist_ok=True)
        screen.capture(PICTURES / f"{name}.png")

    def line(self):
        self.process.stdin.write("\n")
        self.process.stdin.flush()

    def end(self):
        code = self.process.wait(30)
        self.reader.join()
        return code, self.process.stderr.read()

    def stop(self):
        self.process.kill()
        self.process.wait()
        self.reader.join()
        self.process.stdin.close()
        self.process.stdout.close()
        self.process.stderr.close()


class WindowsTest(unittest.TestCase):
    def start(self, *args):
        program = Program(*args)
        self.addCleanup(program.stop)
        program.show()
        return program

    def test_a_click_and_the_keys_that_close(self):
        program = self.start(ROOT / "examples/counter.agc")
        self.assertTrue(screen.per_monitor(program.window), "Windows stretches the window on a scaled screen")
        # The count is in the title, at the top.
        title = (0, 0, 320, 60)
        program.wait_for("first tree", lambda: program.colors(*title) > 8)
        for _ in range(3):
            before = program.part(*title)
            screen.click(program.window, 70, 90)
            program.wait_for("next count", lambda: program.part(*title) != before)
        program.picture("counter")
        screen.press(screen.ALT, screen.F4)
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines, ["ok(3)\n"])

    def test_the_player_on_a_machine_with_no_sound(self):
        with tempfile.TemporaryDirectory(prefix="músic ") as folder:
            for name in ["1 ñ.wav", "2.wav"]:
                with wave.open(str(pathlib.Path(folder, name)), "wb") as file:
                    file.setparams((1, 2, 8000, 0, "NONE", ""))
                    file.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(n / 4))) for n in range(160_000)))
            program = self.start(ROOT / "examples/player/player.agc", folder)
            program.wait_for("rows", lambda: program.colors(500, 80, 800, 108) > 8 and
                             program.colors(500, 115, 800, 143) > 8)
            # The line under the title is short until it says why a track does not play.
            why = (340, 470, 440, 495)
            self.assertEqual(program.colors(*why), 1)
            screen.click(program.window, 700, 94)
            program.wait_for("problem of the track", lambda: program.colors(*why) > 1)
            program.picture("player")
            screen.close(program.process.pid)
            self.assertEqual(program.end(), (0, ""))

    def test_the_dialog_gives_what_the_user_chose(self):
        program = self.start(ROOT / "test/fixtures/files.agc")
        program.wait_for("first tree", lambda: program.colors(0, 0, 400, 640) > 8)
        with tempfile.TemporaryDirectory(prefix="músic ") as folder:
            file = pathlib.Path(folder).resolve() / "1 ñ.mp3"
            file.write_text("")
            for name, said in [(None, "files ok([])\n"), (str(file), f'files ok(["{file.as_posix()}"])\n')]:
                screen.click(program.window, 200, 242)

                def answered():
                    # The dialog takes no answer until it is complete.
                    return said in program.lines or screen.answer(program.process.pid, name)

                program.wait_for(f"answer {said}", answered)
        screen.close(program.process.pid)
        self.assertEqual(program.end(), (0, ""))

    def test_a_dialog_that_opens_behind_another_program_goes_with_its_window(self):
        program = self.start(ROOT / "test/fixtures/after.agc", "late")
        other = self.start(ROOT / "examples/counter.agc")
        other.wait_for("first tree", lambda: other.colors(0, 0, 320, 60) > 8)
        screen.click(other.window, 70, 90)
        other.wait_for("turn", lambda: screen.user32.GetForegroundWindow() == other.window)
        program.line()
        dialog = program.wait_for("dialog", lambda: screen.dialogs(program.process.pid))[0]
        # GPUI closes the dialogs of a window with it, and this one has no window.
        self.assertIsNone(screen.user32.GetWindow(dialog, screen.GW_OWNER))
        program.picture("late")
        program.line()
        program.wait_for("end of the dialog", lambda: "after\n" in program.lines and
                         not screen.windows(program.process.pid))
        program.picture("late-after")
        program.process.stdin.close()
        self.assertEqual(program.end(), (3, ""))
        self.assertEqual(program.lines, ["ok(3)\n", "the loop ended\n", "after\n"])


if __name__ == "__main__":
    unittest.main()
