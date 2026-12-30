"""The screen of Windows, for test/test_after.py."""

import ctypes
import pathlib
import struct
import subprocess
import sys
import zlib
from ctypes import wintypes

HALF_STACK = []
DEBUGGER = pathlib.Path("C:/Program Files (x86)/Windows Kits/10/Debuggers/x64/cdb.exe")

SRCCOPY, CAPTUREBLT = 0x00CC0020, 0x40000000
LEFT, TOP, WIDTH, HEIGHT = 76, 77, 78, 79
WM_SYSCOMMAND, SC_CLOSE = 0x0112, 0xF060

user32 = ctypes.WinDLL("user32", use_last_error=True)
gdi32 = ctypes.WinDLL("gdi32", use_last_error=True)
EachWindow = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

for function, result, arguments in [
    (user32.GetDC, wintypes.HDC, [wintypes.HWND]),
    (user32.ReleaseDC, ctypes.c_int, [wintypes.HWND, wintypes.HDC]),
    (user32.EnumWindows, wintypes.BOOL, [EachWindow, wintypes.LPARAM]),
    (user32.IsWindowVisible, wintypes.BOOL, [wintypes.HWND]),
    (user32.GetWindowThreadProcessId, wintypes.DWORD, [wintypes.HWND, wintypes.LPDWORD]),
    (user32.GetWindowRect, wintypes.BOOL, [wintypes.HWND, wintypes.LPRECT]),
    (user32.GetWindowTextW, ctypes.c_int, [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]),
    (user32.GetClassNameW, ctypes.c_int, [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]),
    (user32.PostMessageW, wintypes.BOOL, [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]),
    (gdi32.CreateCompatibleDC, wintypes.HDC, [wintypes.HDC]),
    (gdi32.CreateCompatibleBitmap, wintypes.HBITMAP, [wintypes.HDC, ctypes.c_int, ctypes.c_int]),
    (gdi32.SelectObject, wintypes.HGDIOBJ, [wintypes.HDC, wintypes.HGDIOBJ]),
    (gdi32.BitBlt, wintypes.BOOL, [wintypes.HDC, *[ctypes.c_int] * 4, wintypes.HDC, *[ctypes.c_int] * 2,
                                   wintypes.DWORD]),
    (gdi32.GetDIBits, ctypes.c_int, [wintypes.HDC, wintypes.HBITMAP, wintypes.UINT, wintypes.UINT, ctypes.c_void_p,
                                     ctypes.c_void_p, wintypes.UINT]),
    (gdi32.DeleteObject, wintypes.BOOL, [wintypes.HGDIOBJ]),
    (gdi32.DeleteDC, wintypes.BOOL, [wintypes.HDC]),
]:
    function.restype, function.argtypes = result, arguments


def checked(result):
    if not result:
        raise ctypes.WinError(ctypes.get_last_error())
    return result


def describe():
    asked = ("[Environment]::OSVersion.VersionString; 'session ' + (Get-Process -Id $PID).SessionId; "
             "Get-CimInstance Win32_VideoController | Format-List Name, DriverVersion, VideoModeDescription")
    subprocess.run(["powershell", "-NoProfile", "-Command", asked], stdout=sys.stderr, timeout=120)


def doing(pid):
    """Where the threads of a program are, when the machine has the debugger of the Windows SDK."""
    if not DEBUGGER.exists():
        return "no debugger here"
    try:
        shown = subprocess.run([str(DEBUGGER), "-pv", "-p", str(pid), "-c", "~*k 40; qd"], stdin=subprocess.DEVNULL,
                               capture_output=True, text=True, errors="replace", timeout=60)
    except subprocess.TimeoutExpired:
        return "the debugger does not end"
    return "\n".join(shown.stdout.splitlines()[-400:])


def capture(picture):
    """Writes the screen to a PNG file and gives its pixels as (blue, green, red)."""
    left, top, width, height = (user32.GetSystemMetrics(which) for which in (LEFT, TOP, WIDTH, HEIGHT))
    data = ctypes.create_string_buffer(width * height * 4)
    # The height is negative: the first row is the one on top.
    header = struct.pack("<IiiHHIIiiII", 40, width, -height, 1, 32, 0, 0, 0, 0, 0, 0)
    screen = checked(user32.GetDC(None))
    memory = checked(gdi32.CreateCompatibleDC(screen))
    bitmap = checked(gdi32.CreateCompatibleBitmap(screen, width, height))
    try:
        before = checked(gdi32.SelectObject(memory, bitmap))
        checked(gdi32.BitBlt(memory, 0, 0, width, height, screen, left, top, SRCCOPY | CAPTUREBLT))
        gdi32.SelectObject(memory, before)
        checked(gdi32.GetDIBits(memory, bitmap, 0, height, data, ctypes.create_string_buffer(header), 0))
    finally:
        gdi32.DeleteObject(bitmap)
        gdi32.DeleteDC(memory)
        user32.ReleaseDC(None, screen)
    blue, green, red = (data.raw[at::4] for at in range(3))
    picture.write_bytes(png(width, height, blue, green, red))
    return zip(blue, green, red)


def png(width, height, blue, green, red):
    pixels = bytearray(width * height * 3)
    pixels[0::3], pixels[1::3], pixels[2::3] = red, green, blue
    rows = b"".join(b"\0" + pixels[at:at + width * 3] for at in range(0, len(pixels), width * 3))

    def chunk(name, body):
        return struct.pack(">I", len(body)) + name + body + struct.pack(">I", zlib.crc32(name + body))

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def windows(pid):
    """The windows of the program that show, the one on top first."""
    found = []

    def add(window, _):
        owner, box = wintypes.DWORD(), wintypes.RECT()
        user32.GetWindowThreadProcessId(window, ctypes.byref(owner))
        if owner.value == pid and user32.IsWindowVisible(window):
            title, kind = ctypes.create_unicode_buffer(200), ctypes.create_unicode_buffer(200)
            user32.GetWindowTextW(window, title, 200)
            user32.GetClassNameW(window, kind, 200)
            user32.GetWindowRect(window, ctypes.byref(box))
            found.append({"window": window, "title": title.value, "class": kind.value,
                          "box": [box.left, box.top, box.right, box.bottom]})
        return True

    checked(user32.EnumWindows(EachWindow(add), 0))
    return found


def close(pid):
    """What the close button sends."""
    checked(user32.PostMessageW(windows(pid)[0]["window"], WM_SYSCOMMAND, SC_CLOSE, 0))


# How the user ends the app.
ENDS = {"closed": close}
