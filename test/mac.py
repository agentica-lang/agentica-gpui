"""The screen of macOS, for test/test_after.py."""

import json
import pathlib
import subprocess
import sys
import tempfile

# Before a command: the main thread, which has the loop, gets half of its stack.
HALF_STACK = ["sh", "-c", 'ulimit -s 4096 && exec "$@"', "sh"]


def describe():
    subprocess.run(["system_profiler", "SPDisplaysDataType"], stdout=sys.stderr, timeout=60)


def doing(pid):
    """Where the threads of a program are, the main one first."""
    sampled = subprocess.run(["sample", str(pid), "2", "-file", "/dev/stdout"], capture_output=True, text=True,
                             timeout=60)
    return "\n".join((sampled.stdout + sampled.stderr).splitlines()[:150])


def capture(picture):
    """Writes the screen to a PNG file and gives its pixels as (blue, green, red)."""
    plain = pathlib.Path(tempfile.gettempdir()) / "gpui-screen.bmp"
    subprocess.run(["screencapture", "-x", str(picture)], check=True, timeout=60)
    subprocess.run(["sips", "-s", "format", "bmp", str(picture), "--out", str(plain)], check=True, timeout=60,
                   stdout=subprocess.DEVNULL)
    data = plain.read_bytes()
    start, bits = int.from_bytes(data[10:14], "little"), int.from_bytes(data[28:30], "little")
    return zip(*(data[start + at::bits // 8] for at in range(3)))


def script(*args):
    ran = subprocess.run(["osascript", *args], capture_output=True, text=True, timeout=60)
    if ran.returncode != 0:
        raise AssertionError(ran.stderr)
    return ran.stdout.strip()


def windows(pid):
    """The windows of the program that the system has on the screen."""
    listed = "ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)))"
    own = f"{listed}.filter(window => window.kCGWindowOwnerPID == {pid})"
    return json.loads(script("-l", "JavaScript", "-e", f"ObjC.import('CoreGraphics'); JSON.stringify({own})"))


def quit_app(pid):
    """What the Dock does."""
    app = f"$.NSRunningApplication.runningApplicationWithProcessIdentifier({pid})"
    answer = script("-l", "JavaScript", "-e", f"ObjC.import('AppKit'); {app}.terminate")
    if answer != "true":
        raise AssertionError(f"the app was not asked to quit: {answer}")


def close(pid):
    """What the user does with the red button."""
    script("-e", f'tell application "System Events" to tell (first process whose unix id is {pid}) '
                 'to click (first button of window 1 whose subrole is "AXCloseButton")')


# How the user ends the app.
ENDS = {"closed": close, "quit": quit_app}
