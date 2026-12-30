"""The screen, the mouse and the keys of Windows, for test/test_after.py and test/test_windows.py."""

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
WM_SETTEXT, WM_COMMAND, WM_SYSCOMMAND, SC_CLOSE = 0x000C, 0x0111, 0x0112, 0xF060
IDOK, IDCANCEL, FILE_NAME = 1, 2, 0x047C
BUTTON_DOWN, BUTTON_UP, KEY_UP = 0x0002, 0x0004, 0x0002
ALT, F4 = 0x12, 0x73
PER_MONITOR, GW_OWNER, DIALOG = 2, 4, "#32770"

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
    (user32.SendMessageTimeoutW, ctypes.c_ssize_t, [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPCWSTR,
                                                    wintypes.UINT, wintypes.UINT, ctypes.c_void_p]),
    (user32.GetForegroundWindow, wintypes.HWND, []),
    (user32.GetWindow, wintypes.HWND, [wintypes.HWND, wintypes.UINT]),
    (user32.GetDlgItem, wintypes.HWND, [wintypes.HWND, ctypes.c_int]),
    (user32.ClientToScreen, wintypes.BOOL, [wintypes.HWND, wintypes.LPPOINT]),
    (user32.SetCursorPos, wintypes.BOOL, [ctypes.c_int, ctypes.c_int]),
    (user32.mouse_event, None, [*[wintypes.DWORD] * 4, ctypes.c_size_t]),
    (user32.keybd_event, None, [wintypes.BYTE, wintypes.BYTE, wintypes.DWORD, ctypes.c_size_t]),
    (user32.GetWindowDpiAwarenessContext, ctypes.c_void_p, [wintypes.HWND]),
    (user32.GetAwarenessFromDpiAwarenessContext, ctypes.c_int, [ctypes.c_void_p]),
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


def pixels(left, top, width, height):
    """A part of the screen, four bytes for each pixel."""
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
    return data.raw


def capture(picture):
    """Writes the screen to a PNG file and gives its pixels as (blue, green, red)."""
    left, top, width, height = (user32.GetSystemMetrics(which) for which in (LEFT, TOP, WIDTH, HEIGHT))
    data = pixels(left, top, width, height)
    blue, green, red = (data[at::4] for at in range(3))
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


def place(window, x, y):
    """The place on the screen of a point in the window, without its frame."""
    point = wintypes.POINT(x, y)
    checked(user32.ClientToScreen(window, ctypes.byref(point)))
    return point.x, point.y


def part(window, left, top, right, bottom):
    """The colors of that part of the window, a number for each pixel."""
    data = pixels(*place(window, left, top), right - left, bottom - top)
    return struct.unpack(f"<{len(data) // 4}I", data)


def click(window, x, y):
    checked(user32.SetCursorPos(*place(window, x, y)))
    user32.mouse_event(BUTTON_DOWN, 0, 0, 0, 0)
    user32.mouse_event(BUTTON_UP, 0, 0, 0, 0)


def press(*keys):
    """Presses the keys together."""
    for key in keys:
        user32.keybd_event(key, 0, 0, 0)
    for key in reversed(keys):
        user32.keybd_event(key, 0, KEY_UP, 0)


def per_monitor(window):
    """Whether the window draws in the pixels of its screen, whatever its scale."""
    return user32.GetAwarenessFromDpiAwarenessContext(user32.GetWindowDpiAwarenessContext(window)) == PER_MONITOR


def dialogs(pid):
    return [found["window"] for found in windows(pid) if found["class"] == DIALOG]


def answer(pid, name):
    """Gives the file to the dialog that is open, if there is one, or cancels it with None."""
    for dialog in dialogs(pid):
        field = user32.GetDlgItem(dialog, FILE_NAME)
        if field and name:
            user32.SendMessageTimeoutW(field, WM_SETTEXT, 0, f'"{name}"', 0, 5000, None)
        if field:
            user32.PostMessageW(dialog, WM_COMMAND, IDOK if name else IDCANCEL, 0)


# How the user ends the app.
ENDS = {"closed": close}
