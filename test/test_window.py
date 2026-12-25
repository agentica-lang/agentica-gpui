"""Real windows on a virtual display: run it with test/hidden.sh."""

import os
import pathlib
import re
import subprocess
import tempfile
import threading
import unittest

from display import Display, wait_for

ROOT = pathlib.Path(__file__).resolve().parent.parent
PICTURES = pathlib.Path(os.environ.get("PICTURES", tempfile.gettempdir()))
EVENT = re.compile(r'event Event\.Widget\((\d+), (\d+), (\d+), (\d+), ""\)')
DRAW = re.compile(r"draw ok\((\d+)\) same (true|false) heard (\d+)")


class Program:
    """An Agentica program with one window, and what it printed so far."""

    def __init__(self, title, *args, size):
        agentica = os.environ.get("AGENTICA", "agentica")
        self.process = subprocess.Popen([agentica, *map(str, args)], stdout=subprocess.PIPE,
                                        stderr=subprocess.PIPE, text=True)
        self.lines = []
        self.reader = threading.Thread(target=lambda: self.lines.extend(iter(self.process.stdout.readline, "")))
        self.reader.start()
        self.display = Display()
        self.window = wait_for(lambda: self.display.window(title), f"window {title}", 60)
        self.display.place(self.window, *size)

    def last(self, pattern):
        found = [tuple(match.groups()) for match in map(pattern.match, list(self.lines)) if match]
        return found[-1] if found else None

    def next(self, pattern, seen):
        return wait_for(lambda: self.last(pattern) if self.last(pattern) != seen else None, f"line after {seen}")

    def end(self):
        code = self.process.wait(20)
        self.reader.join()
        errors = self.process.stderr.read()
        self.process.stdout.close()
        self.process.stderr.close()
        return code, errors


class WindowTest(unittest.TestCase):
    def start(self, *args, **kwargs):
        program = Program(*args, **kwargs)
        self.addCleanup(program.process.kill)
        return program


def part(index):
    """The middle of a part of fixtures/contract.agc, in a window 640 high."""
    return 16 + 62 * index + 25


class ContractTest(WindowTest):
    def contract(self, *args):
        program = self.start("Contract", ROOT / "test/fixtures/contract.agc", *args, size=(400, 640))
        wait_for(lambda: program.last(DRAW), "first tree")
        return program

    def use(self, program, x, index):
        """Clicks a part, and gives the version of the tree that was there, the event and the draw that answers it."""
        shown, before = program.last(DRAW), program.last(EVENT)
        program.display.click(x, part(index))
        version, *event = program.next(EVENT, before)
        self.assertEqual(version, shown[0])
        return event, program.next(DRAW, shown)

    def test_each_use_says_the_tree_the_widget_and_the_number_of_the_value(self):
        program = self.contract()
        program.display.picture(400, 640, PICTURES / "widgets.png")
        self.assertEqual(program.last(DRAW), ("1", "false", "0"))
        self.assertEqual(self.use(program, 200, 1), (["2", "0", "0"], ("2", "false", "0")))
        self.assertEqual(self.use(program, 200, 3), (["4", "1", "1"], ("3", "false", "1")))
        # The app refuses the value: an equal tree comes, and the box is empty again.
        self.assertEqual(self.use(program, 24, 4), (["5", "2", "1"], ("4", "true", "2")))
        self.assertEqual(self.use(program, 24, 4), (["5", "3", "1"], ("5", "true", "3")))
        self.assertEqual(self.use(program, 340, 5), (["6", "4", "2"], ("6", "false", "4")))

        said = program.last(EVENT)
        for x, index in [(200, 0), (200, 2), (200, 7), (200, 8)]:
            program.display.click(x, part(index))

        # From the middle to past the end, in many small moves.
        program.display.move(200, part(6))
        program.display.button(True)
        for x in range(200, 440, 3):
            program.display.move(x, part(6) + 40)
        wait_for(lambda: program.last(EVENT)[3] == "1000", "end of the slider")
        program.display.button(False)
        program.display.move(100, part(6))
        version, number, serial, value = program.last(EVENT)
        self.assertEqual((said[1], number), ("6", "7"))
        wait_for(lambda: program.last(DRAW)[2] == serial, "answer to the last value")
        events = [match.groups() for match in map(EVENT.match, program.lines) if match]
        slid = [event for event in events if event[1] == "7"]
        self.assertEqual([int(event[2]) for event in slid], list(range(5, 5 + len(slid))))
        self.assertEqual(sorted(int(event[3]) for event in slid), [int(event[3]) for event in slid])
        self.assertEqual({event[1] for event in events}, {"2", "4", "5", "6", "7"})
        program.display.picture(400, 640, PICTURES / "widgets-used.png")

        program.display.click(200, part(9))
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines[-1], "ended 1\n")

    def test_a_closed_window_ends_the_app_and_then_its_screen(self):
        program = self.contract("wait")
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines[-3:], ["event Event.Back\n", "ended 0\n", "gone the window is closed\n"])


if __name__ == "__main__":
    unittest.main()
