"""The mouse, the close button, a drop and a picture of the one window of an X display, with the standard library only."""

import ctypes
import struct
import time
import zlib
from ctypes import byref, c_char_p, c_int, c_long, c_uint, c_ulong, c_void_p


class ClientMessage(ctypes.Structure):
    _fields_ = [("type", c_int), ("serial", c_ulong), ("send_event", c_int), ("display", c_void_p),
                ("window", c_ulong), ("message_type", c_ulong), ("format", c_int), ("data", c_long * 5),
                ("pad", c_long * 24)]


class SelectionRequest(ctypes.Structure):
    _fields_ = [("type", c_int), ("serial", c_ulong), ("send_event", c_int), ("display", c_void_p),
                ("owner", c_ulong), ("requestor", c_ulong), ("selection", c_ulong), ("target", c_ulong),
                ("property", c_ulong), ("time", c_ulong), ("pad", c_long * 24)]


class SelectionNotify(ctypes.Structure):
    _fields_ = [("type", c_int), ("serial", c_ulong), ("send_event", c_int), ("display", c_void_p),
                ("requestor", c_ulong), ("selection", c_ulong), ("target", c_ulong), ("property", c_ulong),
                ("time", c_ulong), ("pad", c_long * 24)]


class Image(ctypes.Structure):
    _fields_ = [("width", c_int), ("height", c_int), ("xoffset", c_int), ("format", c_int), ("data", c_void_p),
                ("byte_order", c_int), ("unit", c_int), ("bit_order", c_int), ("pad", c_int), ("depth", c_int),
                ("bytes_per_line", c_int), ("bits_per_pixel", c_int)]


x11 = ctypes.CDLL("libX11.so.6")
xtst = ctypes.CDLL("libXtst.so.6")
x11.XOpenDisplay.restype = x11.XGetImage.restype = c_void_p
x11.XDefaultRootWindow.restype = x11.XInternAtom.restype = c_ulong
x11.XInternAtom.argtypes = [c_void_p, c_char_p, c_int]
x11.XDefaultRootWindow.argtypes = x11.XDestroyImage.argtypes = [c_void_p]
x11.XSync.argtypes = [c_void_p, c_int]
x11.XQueryTree.argtypes = [c_void_p, c_ulong] + [c_void_p] * 4
x11.XFetchName.argtypes = [c_void_p, c_ulong, c_void_p]
x11.XSendEvent.argtypes = [c_void_p, c_ulong, c_int, c_long, c_void_p]
x11.XMoveResizeWindow.argtypes = [c_void_p, c_ulong, c_int, c_int, c_uint, c_uint]
x11.XGetImage.argtypes = [c_void_p, c_ulong, c_int, c_int, c_uint, c_uint, c_ulong, c_int]
x11.XCreateSimpleWindow.restype = c_ulong
x11.XCreateSimpleWindow.argtypes = [c_void_p, c_ulong, c_int, c_int, c_uint, c_uint, c_uint, c_ulong, c_ulong]
x11.XSetSelectionOwner.argtypes = [c_void_p, c_ulong, c_ulong, c_ulong]
x11.XCheckTypedEvent.argtypes = [c_void_p, c_int, c_void_p]
x11.XChangeProperty.argtypes = [c_void_p, c_ulong, c_ulong, c_ulong, c_int, c_int, c_char_p, c_int]
xtst.XTestFakeMotionEvent.argtypes = [c_void_p, c_int, c_int, c_int, c_ulong]
xtst.XTestFakeButtonEvent.argtypes = [c_void_p, c_uint, c_int, c_ulong]


class Display:
    def __init__(self):
        self.x = x11.XOpenDisplay(None)
        assert self.x, "no X display"
        self.root = x11.XDefaultRootWindow(self.x)

    def window(self, title):
        """The window with the title, or None."""
        root, parent, children, count = c_ulong(), c_ulong(), ctypes.POINTER(c_ulong)(), c_uint()
        x11.XQueryTree(self.x, self.root, byref(root), byref(parent), byref(children), byref(count))
        for window in children[:count.value]:
            name = c_char_p()
            if x11.XFetchName(self.x, window, byref(name)) and name.value == title.encode():
                return window
        return None

    def place(self, window, width, height):
        x11.XMoveResizeWindow(self.x, window, 0, 0, width, height)
        x11.XSync(self.x, 0)

    def move(self, x, y):
        xtst.XTestFakeMotionEvent(self.x, -1, int(x), int(y), 0)
        x11.XSync(self.x, 0)

    def button(self, down, button=1):
        xtst.XTestFakeButtonEvent(self.x, button, down, 0)
        x11.XSync(self.x, 0)

    def click(self, x, y, button=1):
        self.move(x, y)
        self.button(True, button)
        self.button(False, button)

    def atom(self, name):
        return x11.XInternAtom(self.x, name, 0)

    def message(self, window, name, *data):
        event = ClientMessage(type=33, window=window, message_type=self.atom(name), format=32)
        event.data[:len(data)] = data
        x11.XSendEvent(self.x, window, 0, 0, byref(event))
        x11.XSync(self.x, 0)

    def close(self, window):
        """What a window manager sends for its close button."""
        self.message(window, b"WM_PROTOCOLS", self.atom(b"WM_DELETE_WINDOW"))

    def event(self, kind, found, what):
        wait_for(lambda: x11.XCheckTypedEvent(self.x, kind, byref(found)), what)
        return found

    def drop(self, window, x, y, uris, answers=True, leaves=False):
        """Drags the list of files from a window of this program to that place and lets it go (XDND 5). With None it refuses
        to give them, and without `answers` it says nothing when the window asks.
        With `leaves` it goes out of the window again."""
        source = x11.XCreateSimpleWindow(self.x, self.root, 2000, 0, 1, 1, 0, 0, 0)
        selection, kind = self.atom(b"XdndSelection"), self.atom(b"text/uri-list")
        x11.XSetSelectionOwner(self.x, selection, source, 0)
        self.move(x, y)
        self.message(window, b"XdndEnter", source, 5 << 24, kind)
        self.message(window, b"XdndPosition", source, 0, x << 16 | y, 0, self.atom(b"XdndActionCopy"))
        asked = self.event(30, SelectionRequest(), "request for the files")
        if uris is not None:
            data = "".join(f"{uri}\r\n" for uri in uris).encode(errors="surrogateescape")
            x11.XChangeProperty(self.x, asked.requestor, asked.property, kind, 8, 0, data, len(data))
        if answers:
            notify = SelectionNotify(type=31, requestor=asked.requestor, selection=selection, target=asked.target,
                                     property=asked.property if uris is not None else 0)
            x11.XSendEvent(self.x, asked.requestor, 0, 0, byref(notify))
        if leaves:
            self.message(window, b"XdndLeave", source)
            return
        self.message(window, b"XdndDrop", source)
        end = self.event(33, ClientMessage(), "answer to the drag")
        while end.message_type != self.atom(b"XdndFinished"):
            end = self.event(33, ClientMessage(), "end of the drag")

    def pixels(self, width, height):
        """The top left corner of the display, three bytes for each pixel."""
        found = x11.XGetImage(self.x, self.root, 0, 0, width, height, 0xFFFFFFFF, 2)
        image = ctypes.cast(found, ctypes.POINTER(Image)).contents
        data = ctypes.string_at(image.data, image.bytes_per_line * height)
        x11.XDestroyImage(found)
        pixels = bytearray(width * height * 3)
        pixels[0::3], pixels[1::3], pixels[2::3] = data[2::4], data[1::4], data[0::4]
        return bytes(pixels)

    def still(self, width, height):
        """The pixels, once some frames in a row are the same."""
        last, same, end = None, 0, time.monotonic() + 20
        while same < 4:
            assert time.monotonic() < end, "the window never stays the same"
            time.sleep(0.05)
            now = self.pixels(width, height)
            same = same + 1 if now == last else 0
            last = now
        return last


def save(pixels, width, path):
    """Writes the pixels as a PNG."""
    row = width * 3
    rows = b"".join(b"\0" + pixels[at:at + row] for at in range(0, len(pixels), row))

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    header = struct.pack(">IIBBBBB", width, len(pixels) // row, 8, 2, 0, 0, 0)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows))
                     + chunk(b"IEND", b""))


def wait_for(check, what, seconds=20):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        found = check()
        if found:
            return found
        time.sleep(0.02)
    raise AssertionError(f"no {what} after {seconds} s")
