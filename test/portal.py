"""A session bus with nothing on it but the file dialogs of the system, which answer at once with what a test says."""

import pathlib
import re
import socket
import struct
import threading

PORTAL = "org.freedesktop.portal"
REQUEST = "/org/freedesktop/portal/desktop/request/1_1/"


class Writer:
    def __init__(self):
        self.data = b""

    def align(self, to):
        self.data += bytes(-len(self.data) % to)
        return self

    def number(self, value):
        self.align(4).data += struct.pack("<I", value)
        return self

    def text(self, text):
        self.number(len(text.encode())).data += text.encode() + b"\0"
        return self

    def signature(self, text):
        self.data += bytes([len(text)]) + text.encode() + b"\0"
        return self


def message(kind, serial, fields, signature, body):
    """`fields` has pairs of a code and its text, path or number."""
    out = Writer()
    for code, value in fields:
        out.align(8).data += bytes([code])
        form = {1: "o", 5: "u", 8: "g"}.get(code, "s")
        out.signature(form)
        {"u": out.number, "g": out.signature}.get(form, out.text)(value)
    if signature:
        out.align(8).data += b"\x08"
        out.signature("g").signature(signature)
    size = len(out.data)
    return struct.pack("<cBBBIII", b"l", kind, 0, 1, len(body), serial, size) + out.align(8).data + body


class Portal:
    """`answers` has for each dialog a pair of the response code and the addresses of the files, or None to say
    nothing. `asked` has what the program sent."""

    def __init__(self, folder, answers):
        self.answers = list(answers)
        self.asked = []
        path = pathlib.Path(folder, "bus")
        self.address = f"unix:path={path}"
        self.server = socket.create_server(str(path), family=socket.AF_UNIX)
        threading.Thread(target=self.accept, daemon=True).start()

    def accept(self):
        while True:
            try:
                peer, _ = self.server.accept()
            except OSError:
                return
            threading.Thread(target=self.serve, args=(peer,), daemon=True).start()

    def close(self):
        self.server.close()

    def serve(self, peer):
        with peer, peer.makefile("rwb", buffering=0) as stream:
            stream.read(1)
            while (line := stream.readline()) and not line.startswith(b"BEGIN"):
                stream.write({b"AUTH": b"OK 0123456789abcdef0123456789abcdef\r\n",
                              b"NEGOTIATE_UNIX_FD": b"ERROR\r\n"}.get(line.split()[0], b"DATA\r\n"))
            stream = peer.makefile("rb")
            serial = 0
            while len(head := stream.read(16)) == 16:
                size, number, fields = struct.unpack("<4xIII", head)
                header = stream.read(fields + -fields % 8)
                body = stream.read(size)
                member = re.search(rb"\x03\x01s\0....(\w+)\0", header, re.S)
                if head[1] != 1 or not member:
                    continue
                for reply in self.replies(member[1].decode(), number, header, body):
                    serial += 1
                    peer.sendall(message(reply[0], serial, *reply[1:]))

    def replies(self, member, number, header, body):
        back = [(5, number), (6, ":1.1"), (7, "org.freedesktop.DBus")]
        if member == "Hello":
            yield 2, back, "s", Writer().text(":1.1").data
        elif member in ("AddMatch", "RemoveMatch"):
            yield 2, back, "", b""
        elif member == "GetNameOwner":
            yield 2, back, "s", Writer().text(":1.2").data
        elif member == "Get" and b"FileChooser" in body:
            yield 2, [(5, number), (6, ":1.1"), (7, ":1.2")], "v", Writer().signature("u").number(4).data
        elif member in ("OpenFile", "SaveFile"):
            self.asked.append((member, body))
            path = REQUEST + re.search(rb"handle_token\0\x01s\0+.\0\0\0(\w+)", body, re.S)[1].decode()
            yield 2, [(5, number), (6, ":1.1"), (7, ":1.2")], "o", Writer().text(path).data
            answer = self.answers.pop(0)
            if answer:
                code, uris = answer
                files = Writer()
                for uri in uris:
                    files.text(uri)
                entry = Writer().number(code).number(0).align(8).text("uris").signature("as").number(len(files.data))
                start = 8
                entry.data += files.data
                entry.data = entry.data[:4] + struct.pack("<I", len(entry.data) - start) + entry.data[8:]
                fields = [(1, path), (2, f"{PORTAL}.Request"), (3, "Response"), (7, ":1.2")]
                yield 4, fields, "ua{sv}", entry.data
        else:
            yield 3, [*back, (4, "org.freedesktop.DBus.Error.ServiceUnknown")], "", b""
