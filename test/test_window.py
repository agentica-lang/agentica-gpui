"""Real windows on a virtual display: run it with test/hidden.sh."""

import math
import os
import pathlib
import re
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import wave

from display import Display, save, wait_for
from portal import Portal

ROOT = pathlib.Path(__file__).resolve().parent.parent
PICTURES = pathlib.Path(os.environ.get("PICTURES", tempfile.gettempdir()))
EVENT = re.compile(r'event Event\.Widget\((\d+), (\d+), (\d+), (\d+), ""\)')
DRAW = re.compile(r"draw ok\((\d+)\) same (true|false) heard (\d+)")


class Program:
    """An Agentica program with one window, and what it printed so far."""

    def __init__(self, *args, env=None):
        agentica = os.environ.get("AGENTICA", "agentica")
        PICTURES.mkdir(parents=True, exist_ok=True)
        self.log = PICTURES / "gpui.log"
        self.process = subprocess.Popen([agentica, *map(str, args)], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                        text=True, env={**(env or os.environ), "GPUI_LOG": str(self.log)})
        self.ended = False
        self.lines = []
        self.reader = threading.Thread(target=lambda: self.lines.extend(iter(self.process.stdout.readline, "")),
                                       daemon=True)
        self.reader.start()

    def show(self, title, size):
        self.display = Display()
        self.window = wait_for(lambda: self.process.poll() is not None or self.display.window(title),
                               f"window {title}", 60)
        assert self.process.poll() is None, "the program ended with no window"
        self.size = size
        self.display.place(self.window, *size)
        # The window comes before its first tree: an empty page has one color, and text has many.
        try:
            wait_for(lambda: self.process.poll() is not None or self.colors() > 8, "first tree")
        except AssertionError:
            WindowTest.draws = WindowTest.draws or False
            raise
        assert self.process.poll() is None, "the program ended with nothing drawn"

    def colors(self):
        return len(set(zip(*[iter(self.display.pixels(*self.size))] * 3)))

    def keep(self, name):
        """Saves the screen as the test left it, and what GPUI said."""
        save(Display().pixels(1000, 900), 1000, PICTURES / f"{name}.png")
        if self.log.exists():
            self.log.replace(PICTURES / f"{name}.log")

    def picture(self, name):
        save(self.display.still(*self.size), self.size[0], PICTURES / f"{name}.png")

    def last(self, pattern):
        found = [tuple(match.groups()) for match in map(pattern.match, list(self.lines)) if match]
        return found[-1] if found else None

    def next(self, pattern, seen):
        return wait_for(lambda: self.last(pattern) if self.last(pattern) != seen else None, f"line after {seen}")

    def cpu(self):
        """The seconds that the program worked in the next one."""
        # The CPU clock of another process, as clock_getcpuclockid(3) numbers it. The ticks of /proc are 10 ms, and at
        # rest the loop of GPUI and the program take as much, 60 times a second.
        clock = ~self.process.pid << 3 | 2
        before = time.clock_gettime(clock)
        time.sleep(1)
        return time.clock_gettime(clock) - before

    def end(self):
        code = self.process.wait(20)
        self.ended = True
        self.reader.join()
        errors = self.process.stderr.read()
        self.process.stdout.close()
        self.process.stderr.close()
        return code, errors

    def stop(self):
        if not self.ended:
            self.process.kill()
            sys.stderr.write(self.end()[1])


class WindowTest(unittest.TestCase):
    # False when the first window stays empty: such a display has nothing for the other tests.
    draws = None

    def start(self, title, *args, size, env=None):
        if WindowTest.draws is False:
            self.fail("the first window stayed empty")
        program = Program(*args, env=env)
        self.addCleanup(program.stop)
        self.addCleanup(program.keep, self.id())
        program.show(title, size)
        WindowTest.draws = True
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
        program.display.still(*program.size)
        shown, before = program.last(DRAW), program.last(EVENT)
        program.display.click(x, part(index))
        version, *event = program.next(EVENT, before)
        self.assertEqual(version, shown[0])
        return event, program.next(DRAW, shown)

    def test_each_use_says_the_tree_the_widget_and_the_number_of_the_value(self):
        program = self.contract()
        program.picture("widgets")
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
        program.picture("widgets-used")

        program.display.click(200, part(9))
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines[-1], "ended 1\n")
        # The move after the release said nothing.
        slid = [match.groups() for match in map(EVENT.match, program.lines) if match and match[2] == "7"]
        self.assertEqual(slid[-1][3], "1000")

    def test_no_click_is_lost_while_the_tree_changes(self):
        program = self.contract()
        for _ in range(60):
            program.display.click(200, part(1))
        program.display.click(200, part(9))
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines[-1], "ended 60\n")

    def test_a_closed_window_ends_the_app_and_then_its_screen(self):
        program = self.contract("wait")
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines[-3:], ["event Event.Back\n", "ended 0\n", "gone the window is closed\n"])


def tone(path, seconds):
    with wave.open(str(path), "wb") as file:
        file.setparams((1, 2, 8000, 0, "NONE", ""))
        file.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(n / 4))) for n in range(8000 * seconds)))


class PlayerTest(WindowTest):
    SIZE = (960, 640)
    PLAYER = ROOT / "examples/player/player.agc"

    def folder(self, tracks, seconds=20):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        if tracks:
            tone(pathlib.Path(folder.name, "tone"), seconds)
            pathlib.Path(folder.name, "0000 broken.mp3").write_text("not audio")
        for name in tracks:
            pathlib.Path(folder.name, name).hardlink_to(pathlib.Path(folder.name, "tone"))
        return folder.name

    def rows(self, program, top, bottom, right=960):
        line = 3 * self.SIZE[0]
        pixels = program.display.pixels(*self.SIZE)
        return b"".join(pixels[at:at + 3 * right] for at in range(top * line, bottom * line, line))

    def wait_for_no_dialog(self, program):
        """While a dialog is open the button that opens a folder is pale, and takes no click."""
        def button():
            rows = self.rows(program, 36, 60)
            return b"".join(rows[at + 3 * 830:at + 3 * 856] for at in range(0, len(rows), 3 * self.SIZE[0]))

        wait_for(lambda: min(button()) < 60, "end of the dialog")

    def moves(self, program, top, bottom, what):
        """The left panel changes there with nobody at the mouse."""
        before = self.rows(program, top, bottom, 460)
        wait_for(lambda: self.rows(program, top, bottom, 460) != before, what)

    def test_plays_one_of_many_tracks_and_closes_meanwhile(self):
        name = "Canción 🎵 with a name that does not fit in the panel at the right of the window"
        folder = self.folder([f"{n:04} {name}.wav" for n in range(1, 1001)])
        program = self.start("Player", self.PLAYER, folder, size=self.SIZE)
        program.display.still(*self.SIZE)
        # The first track is no audio, and the next press plays another one.
        program.display.click(700, 94)
        program.display.click(700, 129)
        program.display.move(470, 620)
        self.moves(program, 505, 526, "position that moves")
        self.moves(program, 160, 400, "picture that moves")
        save(program.display.pixels(*self.SIZE), self.SIZE[0], PICTURES / "player.png")

        program.display.click(236, 564)
        program.display.move(470, 620)
        program.picture("player-paused")
        self.assertEqual(len(set(zip(*[iter(self.rows(program, 628, 638))] * 3))), 1, "a list past its panel")

        # Another row under the mouse after the wheel, and it plays.
        program.display.move(700, 300)
        program.display.still(*self.SIZE)
        before = self.rows(program, 100, 560)
        title = self.rows(program, 432, 492, 460)
        for _ in range(3):
            program.display.click(700, 300, 5)
        wait_for(lambda: self.rows(program, 100, 560) != before, "scroll")
        self.assertEqual(self.rows(program, 432, 492, 460), title)
        program.display.click(700, 300)
        wait_for(lambda: self.rows(program, 432, 492, 460) != title, "title of the row")
        self.moves(program, 160, 400, "picture that moves again")
        save(program.display.pixels(*self.SIZE), self.SIZE[0], PICTURES / "player-scrolled.png")
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))

    def test_a_file_plays_at_once(self):
        folder = self.folder(["1.wav", "2.wav"])
        program = self.start("Player", self.PLAYER, pathlib.Path(folder, "2.wav"), size=self.SIZE)
        self.moves(program, 505, 526, "position that moves")
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))

    def says_why(self, program):
        """The line under the title is long, and nothing plays."""
        def line():
            rows = self.rows(program, 472, 492, 440)
            return len({rows[at:at + 3] for y in range(20) for at in range(3 * (440 * y + 300), 3 * 440 * (y + 1), 3)})

        wait_for(lambda: line() > 1, "problem of the track")
        program.picture("player-problem")
        program.display.close(program.window)
        return program.end()

    def test_a_file_that_is_no_audio_says_why(self):
        folder = self.folder(["1.wav"])
        program = self.start("Player", self.PLAYER, pathlib.Path(folder, "0000 broken.mp3"), size=self.SIZE)
        self.assertEqual(self.says_why(program), (0, ""))

    def test_a_machine_with_no_sound_says_why(self):
        # hidden.sh leaves no device to find.
        self.assertEqual(os.environ.get("ALSA_CONFIG_PATH"), "/dev/null")
        folder = self.folder(["1.wav"])
        env = {name: value for name, value in os.environ.items() if name != "PLAYER_SILENT"}
        program = self.start("Player", self.PLAYER, pathlib.Path(folder, "1.wav"), size=self.SIZE, env=env)
        # The libraries of the system say on stderr what they miss.
        self.assertEqual(self.says_why(program)[0], 0)

    def test_opens_drops_removes_saves_and_clears(self):
        folder = pathlib.Path(self.folder(["1.wav", "2.wav", "3 ñ #.wav"]))
        lists = tempfile.TemporaryDirectory()
        self.addCleanup(lists.cleanup)
        saved = pathlib.Path(lists.name, "mine.m3u8")
        chosen = [(1, []), (0, [saved.with_suffix("").as_uri()]), (0, [saved.as_uri()]), (0, [folder.as_uri()])]
        portal = Portal(lists.name, chosen)
        self.addCleanup(portal.close)
        program = self.start("Player", self.PLAYER, size=self.SIZE,
                             env={**os.environ, "DBUS_SESSION_BUS_ADDRESS": portal.address})
        files, open_folder, keep, clear = [(x, 48) for x in (809, 843, 877, 911)]

        def panel(top=70, bottom=600):
            line, pixels = 3 * self.SIZE[0], program.display.pixels(*self.SIZE)
            return b"".join(pixels[y * line + 3 * 480:(y + 1) * line] for y in range(top, bottom))

        # The first row is the one that plays, and has a color of its own.
        first_row = lambda: self.rows(program, 80, 81)[3 * 600:3 * 601]
        fifth_row = lambda: panel(94 + 4 * 35 - 15, 94 + 4 * 35 + 15)

        def changes(x, y, what):
            before = panel()
            program.display.click(x, y)
            program.display.move(700, 620)
            wait_for(lambda: panel() != before, what)

        empty = panel()

        program.display.click(*files)
        wait_for(lambda: portal.asked, "dialog")
        program.display.move(700, 620)
        self.wait_for_no_dialog(program)
        paths = [folder / name for name in ("1.wav", "2.wav", "3 ñ #.wav")]
        program.display.drop(program.window, 700, 300, [path.as_uri() for path in paths])
        self.moves(program, 505, 526, "position of the first track")
        program.display.move(700, 620)
        no_row, playing = fifth_row(), first_row()
        program.display.drop(program.window, 700, 300, [paths[0].as_uri(), paths[0].as_uri()])
        wait_for(lambda: fifth_row() != no_row, "two more tracks")
        program.display.click(911, 94 + 4 * 35)
        program.display.move(700, 620)
        wait_for(lambda: fifth_row() == no_row, "row that left")
        changes(911, 94, "first row that left")
        wait_for(lambda: first_row() == playing, "next track")
        program.display.click(*keep)
        # The notice takes the place of the first row once the list is saved.
        wait_for(lambda: first_row() != playing, "notice of the list")
        self.assertEqual(saved.read_text(), "".join(f"{line}\n" for line in ["#EXTM3U", *paths[1:], paths[0]]))

        paths[2].unlink()
        program.display.click(*clear)
        wait_for(lambda: panel() == empty, "empty list")
        changes(*files, "list that comes back")
        self.moves(program, 505, 526, "position of the list")
        save(program.display.pixels(*self.SIZE), self.SIZE[0], PICTURES / "player-list.png")
        changes(*open_folder, "tracks of the folder")
        self.assertEqual([member for member, _ in portal.asked], ["OpenFile", "SaveFile", "OpenFile", "OpenFile"])
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))

    def test_a_list_stays_where_it_was_scrolled_to(self):
        folder = self.folder([f"{n:03}.wav" for n in range(1, 200)], seconds=120)
        portal = Portal(folder, [(1, []), (0, [pathlib.Path(folder).as_uri()])])
        self.addCleanup(portal.close)
        program = self.start("Player", self.PLAYER, folder, size=self.SIZE,
                             env={**os.environ, "DBUS_SESSION_BUS_ADDRESS": portal.address})

        def lists():
            line = 3 * self.SIZE[0]
            pixels = program.display.pixels(*self.SIZE)
            return b"".join(pixels[y * line + 3 * 480:(y + 1) * line] for y in range(80, 600))

        def changes(before, what):
            wait_for(lambda: lists() != before, what)

        # The mouse starts over a row, which GPUI only draws again after the mouse was over another one.
        colors = lambda: {self.rows(program, y, y + 1)[3 * 850:3 * 851] for y in range(94, 590, 35)}
        program.display.move(700, 300)
        wait_for(lambda: len(colors()) == 2, "row with the mouse over it")
        program.display.move(470, 620)
        wait_for(lambda: len(colors()) == 1, "rows with no mouse over them")
        first = lists()[120 * 1440:]
        program.display.move(700, 300)
        top = lists()
        for _ in range(10):
            program.display.click(700, 300, 5)
        changes(top, "scroll")
        program.display.still(*self.SIZE)
        before = lists()
        program.display.click(700, 300)
        changes(before, "row that plays")
        program.display.move(470, 620)
        self.moves(program, 505, 526, "position that moves")
        there = lists()
        # A file that is no music brings the notice, and the dialog to save takes it away.
        program.display.drop(program.window, 700, 300, [pathlib.Path(__file__).as_uri()])
        program.display.move(470, 620)
        changes(there, "notice")
        program.display.click(877, 48)
        program.display.move(470, 620)
        wait_for(lambda: lists() == there, "the same rows")
        self.wait_for_no_dialog(program)
        for what in ("options over the rows", "the rows back in their place"):
            now = lists()
            program.display.click(440, 607)
            program.display.move(470, 620)
            changes(now, what)
        wait_for(lambda: lists() == there, "the same rows after the options")
        # Another list starts at its top.
        program.display.click(843, 48)
        program.display.move(470, 620)
        wait_for(lambda: lists()[120 * 1440:] == first, "top of the new list")
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))

    def test_the_options_change_the_picture_which_rests_with_the_sound(self):
        program = self.start("Player", self.PLAYER, self.folder(["1.wav", "2.wav"]), size=self.SIZE)
        gear, bars, close, play = (440, 607), (640, 128), (700, 296), (236, 555)
        back = bytes((0x0E, 0x0E, 0x16))
        corner = lambda: self.rows(program, 30, 31, 460)[3 * 440:3 * 441]
        panel = lambda: b"".join(self.rows(program, y, y + 1)[3 * 480:] for y in range(70, 600, 5))
        program.display.still(*self.SIZE)
        closed = panel()
        program.display.click(*gear)
        wait_for(lambda: panel() != closed, "options")
        program.display.click(*bars)
        wait_for(lambda: corner() == back, "bars")
        rest = self.rows(program, 20, 400, 460)
        program.display.click(700, 377)
        wait_for(lambda: self.rows(program, 20, 250, 460) != rest[:3 * 460 * 230], "a high bar")
        moving = program.cpu()
        program.display.click(*play)
        wait_for(lambda: self.rows(program, 20, 400, 460) == rest, "bars at rest")
        self.assertLess(program.cpu(), moving / 2)
        program.display.click(*close)
        program.display.move(470, 630)
        # The track that was picked is another row now.
        wait_for(lambda: panel()[-3 * 480 * 60:] == closed[-3 * 480 * 60:], "the list alone")
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))

    def test_a_folder_with_no_music(self):
        program = self.start("Player", self.PLAYER, self.folder([]), size=self.SIZE)
        program.display.click(236, 564)
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))

    def test_a_path_with_nothing_to_play_ends_with_no_window(self):
        for args, code, said in [(["a", "b"], 2, "usage: "), (["/nowhere"], 1, "no file or folder at /nowhere\n"),
                                 ([__file__], 1, f"{__file__} is not an MP3, FLAC or WAV file, nor a list\n")]:
            program = Program(self.PLAYER, *args)
            self.addCleanup(program.stop)
            ended, errors = program.end()
            self.assertEqual((ended, errors.startswith(said)), (code, True), errors)


class PicturesTest(WindowTest):
    def test_a_picture_takes_its_room_and_a_missing_one_says_so(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        red, green, blue = b"\xff\0\0", b"\0\xff\0", b"\0\0\xff"
        save(red * 600 * 200, 600, pathlib.Path(folder.name, "wide.png"))
        save(green * 40 * 20, 40, pathlib.Path(folder.name, "small.png"))
        shape = '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><path fill="#00f" d="M0 0h40v20H0z"/></svg>'
        pathlib.Path(folder.name, "shape.svg").write_text(shape)
        pathlib.Path(folder.name, "broken.svg").write_text("no picture")
        program = self.start("Pictures", ROOT / "test/fixtures/pictures.agc", folder.name, size=(400, 640))

        def color(x, y):
            at = 3 * (y * 400 + x)
            return program.display.pixels(400, 640)[at:at + 3]

        wait_for(lambda: color(200, 77) == red and color(200, 160) == green
                 and color(88, 193) == blue, "pictures")
        program.picture("pictures")
        # In a column: as wide as it, or as the file, in the middle.
        self.assertEqual([color(20, 77), color(380, 77), color(182, 160), color(218, 160)], [red, red, green, green])
        self.assertNotIn(green, [color(177, 160), color(223, 160)])
        # In a row: its own size, at its place.
        self.assertEqual([color(20, 193), color(52, 193)], [green, green])
        self.assertNotEqual(color(60, 193), green)
        self.assertEqual([color(70, 193), color(106, 193)], [blue, blue])
        self.assertNotEqual(color(112, 193), blue)

        pixels = program.display.still(400, 640)
        rows = [set(zip(*[iter(pixels[at:at + 1200])] * 3)) for at in range(0, len(pixels), 1200)]
        # The same picture whole in a column and in the room that is left, and a line of text for each missing one.
        self.assertAlmostEqual(sum(tuple(red) in row for row in rows), 2 * 368 / 3, delta=3)
        self.assertTrue(all(any(len(row) > 4 for row in rows[at:at + 12]) for at in (222, 250)))

        # The icon is no picture, so that its button is as wide as one with a text.
        program.display.click(40, 610)
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines, ["ok(1)\n"])


class CanvasTest(WindowTest):
    BACK, GREEN, RED, BLUE = (32, 32, 32), (0, 255, 0), (255, 0, 0), (0, 0, 255)

    def shot(self):
        width, height = self.program.size
        pixels = self.program.display.pixels(width, height)
        return lambda x, y: tuple(pixels[3 * (int(y) * width + int(x)):][:3])

    def shows(self, what, check):
        """Waits for a picture that is right, and gives it."""
        def look():
            shot = self.shot()
            return shot if check(shot) else None
        return wait_for(look, what)

    def next(self):
        self.program.display.click(200, 32)

    def right(self, shot):
        """The shapes of the fixture, in the place that the first one fills."""
        width, height = self.program.size
        top = next((y for y in range(height) if shot(0.6 * width, y) == self.BACK), height)
        left, right, bottom = 16, width - 16, height - 16
        if bottom - top < 100:
            return False
        short = min(right - left, bottom - top)
        at = lambda x, y: shot(left + x * (right - left), top + y * (bottom - top))
        round_at = lambda dx, dy: shot((left + right) / 2 + dx * short, (top + bottom) / 2 + dy * short)
        inside = [round_at(dx, dy) for dx, dy in [(0.23, 0), (-0.23, 0), (0, 0.23), (0, -0.23)]]
        outside = [round_at(dx, dy) for dx, dy in [(0.27, 0), (-0.27, 0), (0, 0.27), (0, -0.27), (0.2, 0.2)]]
        return (inside == [self.GREEN] * 4 and outside == [self.BACK] * 5
                # A triangle, and a see-through line, one color to its round end.
                and [at(0.95, 0.1), at(0.8, 0.3)] == [self.BLUE, self.BACK]
                and self.BACK != at(0.5, 0.92) == at(0.79, 0.92) == shot(left + 0.8 * (right - left) + 0.02 * short, top + 0.92 * (bottom - top))
                # A bar thinner than a pixel shows.
                and any(at(0.1 + n / (right - left), 0.7) != self.BACK for n in (-1, 0, 1))
                # What is outside the canvas is cut, at the top and at the left.
                and at(0.05, 0.02) == self.RED and shot(left + 5, top - 2) not in (self.RED, self.BACK)
                and shot(left - 2, top + 5) != self.RED)

    def test_shapes_follow_the_window_the_tree_and_the_frames(self):
        self.program = program = self.start("Canvas", ROOT / "test/fixtures/canvas.agc", size=(400, 640))
        self.shows("shapes", self.right)
        program.picture("canvas")
        program.size = (400, 300)
        program.display.place(program.window, *program.size)
        self.shows("shapes in a smaller window", self.right)

        # It leaves with its shapes, and comes back with them.
        self.next()
        self.shows("no canvas", lambda shot: shot(200, 280) not in (self.BACK, self.GREEN))
        self.next()
        self.shows("shapes that are back", self.right)

        # A canvas that moves, and a press while it does.
        self.next()
        middle = lambda shot: shot(200, 280)
        self.shows("a frame", lambda shot: middle(shot) == self.RED)
        self.shows("another frame", lambda shot: middle(shot) == self.BLUE)
        # The first second costs some times more.
        time.sleep(1)
        moving = program.cpu()
        self.next()
        program.display.move(5, 5)
        program.display.still(*program.size)
        # At rest nothing is drawn.
        self.assertLess(program.cpu(), moving / 2)
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))
        self.assertRegex(program.lines[-1], r"^ok\(Model\(step: 4, frames: \d+\)\)$")


class FlipsTest(WindowTest):
    def test_the_pictures_that_left_are_let_go(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        first = pathlib.Path(folder.name, "0.png")
        save(b"\xff\0\0" * 2000 * 1000, 2000, first)
        for n in range(1, 200):
            pathlib.Path(folder.name, f"{n}.png").hardlink_to(first)
        save(b"\0\xff\0" * 2000 * 1000, 2000, pathlib.Path(folder.name, "200.png"))
        program = self.start("Flips", ROOT / "test/fixtures/flips.agc", folder.name, size=(400, 640))
        middle = 3 * (200 * 400 + 200)

        def shows(color):
            wait_for(lambda: program.display.pixels(400, 640)[middle:middle + 3] == color, "picture")
            program.display.still(400, 640)

        def memory():
            status = pathlib.Path(f"/proc/{program.process.pid}/status").read_text()
            return int(re.search(r"VmRSS:\s+(\d+)", status)[1])

        shows(b"\xff\0\0")
        before = memory()
        program.display.click(200, 32)
        shows(b"\0\xff\0")
        # Some 50 of them are loaded, of 8 MB each.
        self.assertLess(memory() - before, 200_000)
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))


class FilesTest(WindowTest):
    def files(self, env=None):
        return self.start("Files", ROOT / "test/fixtures/files.agc", size=(400, 640), env=env)

    def dialogs(self, *answers):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        portal = Portal(folder.name, answers)
        self.addCleanup(portal.close)
        return portal, self.files({**os.environ, "DBUS_SESSION_BUS_ADDRESS": portal.address})

    def says(self, program, line):
        wait_for(lambda: f"{line}\n" in program.lines, line)

    def choose(self, program, index):
        program.display.click(200, 16 + 155 * index + 71)

    def test_a_drop_gives_all_the_paths(self):
        program = self.files()
        odd = ["file:///music/01%20Canci%C3%B3n%20%231.mp3", "file:///music", "file:///50%25%0A.mp3", "file:///not%FFtext.mp3",
               "https://example.com/a.mp3", "http://localhost/a.mp3", "trash:///a.mp3"]
        program.display.drop(program.window, 200, 300, odd)
        self.says(program, r'dropped 3 ["/music/01 Canción #1.mp3", "/music", "/50%\n.mp3"]')
        # A source that refuses, one that says nothing and one with no files give no event, nor the files of before.
        program.display.drop(program.window, 200, 300, ["file:///left.mp3"], leaves=True)
        program.display.drop(program.window, 200, 300, None)
        program.display.drop(program.window, 200, 300, None, answers=False)
        program.display.drop(program.window, 200, 300, ["https://example.com/a.mp3"])
        # More than the 4 KB that GPUI reads, and a line there that is no text.
        many = [f"/music/{'long ' * 20}{n}.mp3" for n in range(1000)]
        uris = ["file://" + path.replace(" ", "%20") for path in many]
        program.display.drop(program.window, 200, 50, [*uris[:900], "file:///\udcff", *uris[900:]])
        self.says(program, "dropped 1000 [" + ", ".join(f'"{path}"' for path in many) + "]")
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines[-1], "ok(2)\n")

    def test_the_dialogs_give_what_the_user_chose(self):
        portal, program = self.dialogs((0, ["file:///a%20%C3%B1.mp3", "file:///b.mp3"]), (1, []), (0, ["file:///music"]),
                                       (1, []), (0, ["file:///music/x.m3u8"]), (1, []), (0, ["file:///not%FFtext"]))
        said = [(1, 'files ok(["/a ñ.mp3", "/b.mp3"])'), (1, "files ok([])"), (2, 'folder ok(some("/music"))'),
                (2, "folder ok(none)"), (3, 'save ok(some("/music/x.m3u8"))'), (3, "save ok(none)")]
        for index, line in said:
            self.choose(program, index)
            self.says(program, line)
        self.choose(program, 1)
        wait_for(lambda: "not UTF-8" in program.lines[-1], "error of the name")
        self.assertEqual([member for member, _ in portal.asked], ["OpenFile"] * 4 + ["SaveFile"] * 2 + ["OpenFile"])
        self.assertIn(b"list.m3u8\0", portal.asked[4][1])
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))

    def test_a_dialog_that_stays_open_stops_neither_a_drop_nor_the_end(self):
        portal, program = self.dialogs(None, (0, ["file:///music"]))
        self.choose(program, 1)
        wait_for(lambda: portal.asked, "dialog")
        self.choose(program, 2)
        self.says(program, 'folder ok(some("/music"))')
        program.display.drop(program.window, 200, 300, ["file:///a.mp3"])
        self.says(program, 'dropped 1 ["/a.mp3"]')
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))

    def test_a_system_with_no_dialogs_says_so(self):
        program = self.files()
        self.choose(program, 1)
        wait_for(lambda: program.lines, "answer")
        self.assertIn("the system shows no file dialog, which needs xdg-desktop-portal: ", program.lines[0])
        program.display.close(program.window)
        self.assertEqual(program.end()[0], 0)


class DeepTest(WindowTest):
    def test_a_tree_at_the_depth_limit_draws(self):
        program = self.start("Deep", ROOT / "test/fixtures/deep.agc", size=(400, 640))
        program.picture("deep")
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines, ["ok(0)\n"])


class CounterTest(WindowTest):
    def test_the_example_of_the_readme(self):
        program = self.start("Counter", ROOT / "examples/counter.agc", size=(320, 160))
        for _ in range(3):
            program.display.click(70, 90)
        program.picture("counter")
        program.display.close(program.window)
        self.assertEqual(program.end(), (0, ""))
        self.assertEqual(program.lines, ["ok(3)\n"])


if __name__ == "__main__":
    unittest.main()
