"""The mouse, the close button and a picture of the one window of an X display, with the standard library only."""

import ctypes
import struct
import time
import zlib
from ctypes import byref, c_char_p, c_int, c_long, c_uint, c_ulong, c_void_p


class ClientMessage(ctypes.Structure):
    _fields_ = [("type", c_int), ("serial", c_ulong), ("send_event", c_int), ("display", c_void_p),
                ("window", c_ulong), ("message_type", c_ulong), ("format", c_int), ("data", c_long * 5),
                ("pad", c_long * 24)]


class Image(ctypes.Structure):
    _fields_ = [("width", c_int), ("height", c_int), ("xoffset", c_int), ("format", c_int), ("data", c_void_p),
                ("byte_order", c_int), ("unit", c_int), ("bit_order", c_int), ("pad", c_int), ("depth", c_int),
                ("bytes_per_line", c_int), ("bits_per_pixel", c_int)]


x11 = ctypes.CDLL("libX11.so.6")
xtst = ctypes.CDLL("libXtst.so.6")
x11.XOpenDisplay.restype = x11.XGetImage.restype = c_void_p
x11.XDefaultRootWindow.restype = x11.XInternAtom.restype = c_ulong
x11.XInternAtom.argtypes = [c_void_p, c_char_p, c_int]
x11.XDefaultRootWindow.argtypes = x11.XFlush.argtypes = [c_void_p]
x11.XSync.argtypes = [c_void_p, c_int]
x11.XQueryTree.argtypes = [c_void_p, c_ulong] + [c_void_p] * 4
x11.XFetchName.argtypes = [c_void_p, c_ulong, c_void_p]
x11.XSendEvent.argtypes = [c_void_p, c_ulong, c_int, c_long, c_void_p]
x11.XMoveResizeWindow.argtypes = [c_void_p, c_ulong, c_int, c_int, c_uint, c_uint]
x11.XGetImage.argtypes = [c_void_p, c_ulong, c_int, c_int, c_uint, c_uint, c_ulong, c_int]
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

    def close(self, window):
        """What a window manager sends for its close button."""
        protocols = x11.XInternAtom(self.x, b"WM_PROTOCOLS", 0)
        delete = x11.XInternAtom(self.x, b"WM_DELETE_WINDOW", 0)
        event = ClientMessage(type=33, window=window, message_type=protocols, format=32)
        event.data[0] = delete
        x11.XSendEvent(self.x, window, 0, 0, byref(event))
        x11.XSync(self.x, 0)

    def picture(self, width, height, path):
        """Writes a PNG of the top left corner of the display."""
        image = ctypes.cast(x11.XGetImage(self.x, self.root, 0, 0, width, height, 0xFFFFFFFF, 2),
                            ctypes.POINTER(Image)).contents
        data = ctypes.string_at(image.data, image.bytes_per_line * height)
        rows = bytearray()
        for y in range(height):
            row = data[y * image.bytes_per_line:][:width * 4]
            pixels = bytearray(width * 3)
            pixels[0::3], pixels[1::3], pixels[2::3] = row[2::4], row[1::4], row[0::4]
            rows += b"\0" + pixels

        def chunk(kind, body):
            return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

        header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
        with open(path, "wb") as file:
            file.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes(rows)))
                       + chunk(b"IEND", b""))


def wait_for(check, what, seconds=20):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        found = check()
        if found:
            return found
        time.sleep(0.02)
    raise AssertionError(f"no {what} after {seconds} s")
