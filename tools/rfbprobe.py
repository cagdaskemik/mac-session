#!/usr/bin/env python3
"""Minimal RFB client: handshake, auth (VNC type 2 or Apple ARD type 30), one raw frame to PNG.

Usage: rfbprobe.py host port out.png [ard|vnc]
Credentials come from env only (RFB_USER, RFB_PASS); nothing is printed except protocol facts.
"""
import hashlib, os, random, socket, struct, sys, time, zlib


def recvn(s, n):
    buf = b""
    while len(buf) < n:
        chunk = s.recv(n - len(buf))
        if not chunk:
            raise EOFError(f"closed after {len(buf)}/{n} bytes")
        buf += chunk
    return buf


def vnc_auth(s, password):
    from Crypto.Cipher import DES
    challenge = recvn(s, 16)
    key = (password.encode()[:8]).ljust(8, b"\0")
    key = bytes(int(f"{b:08b}"[::-1], 2) for b in key)  # VNC reverses the bits of each key byte
    s.sendall(DES.new(key, DES.MODE_ECB).encrypt(challenge))


def ard_auth(s, user, password):
    from Crypto.Cipher import AES
    gen, keylen = struct.unpack(">HH", recvn(s, 4))
    prime = int.from_bytes(recvn(s, keylen), "big")
    server_pub = int.from_bytes(recvn(s, keylen), "big")
    priv = random.SystemRandom().getrandbits(keylen * 8 - 1) | 1
    pub = pow(gen, priv, prime)
    shared = pow(server_pub, priv, prime)
    key = hashlib.md5(shared.to_bytes(keylen, "big")).digest()
    creds = bytearray(os.urandom(128))
    u, p = user.encode()[:63], password.encode()[:63]
    creds[0:len(u) + 1] = u + b"\0"
    creds[64:64 + len(p) + 1] = p + b"\0"
    s.sendall(AES.new(key, AES.MODE_ECB).encrypt(bytes(creds)) + pub.to_bytes(keylen, "big"))


def png(path, w, h, rgb):
    raw = b"".join(b"\0" + rgb[y * w * 3:(y + 1) * w * 3] for y in range(h))
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def main():
    host, port, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    mode = sys.argv[4] if len(sys.argv) > 4 else "ard"
    s = socket.create_connection((host, port), timeout=30)
    banner = recvn(s, 12)
    print("banner:", banner.decode().strip())
    s.sendall(b"RFB 003.008\n")
    n = recvn(s, 1)[0]
    if n == 0:
        ln = struct.unpack(">I", recvn(s, 4))[0]
        print("refused:", recvn(s, ln).decode(errors="replace"))
        return 2
    types = list(recvn(s, n))
    print("security types:", types)
    want = 30 if mode == "ard" else 2
    if want not in types:
        print(f"type {want} not offered")
        return 3
    s.sendall(bytes([want]))
    if want == 30:
        ard_auth(s, os.environ["RFB_USER"], os.environ["RFB_PASS"])
    else:
        vnc_auth(s, os.environ["RFB_PASS"])
    result = struct.unpack(">I", recvn(s, 4))[0]
    if result != 0:
        try:
            ln = struct.unpack(">I", recvn(s, 4))[0]
            reason = recvn(s, ln).decode(errors="replace")
        except Exception:
            reason = "?"
        print("auth failed:", result, reason)
        return 4
    print("auth ok via type", want)
    s.sendall(b"\x01")  # ClientInit, shared
    w, h = struct.unpack(">HH", recvn(s, 4))
    recvn(s, 16)
    name = recvn(s, struct.unpack(">I", recvn(s, 4))[0]).decode(errors="replace")
    print(f"server init: {w}x{h} name={name!r}")
    # 32 bpp, depth 24, little endian, true colour, r/g/b shifts 16/8/0
    s.sendall(struct.pack(">BxxxBBBBHHHBBBxxx", 0, 32, 24, 0, 1, 255, 255, 255, 16, 8, 0))
    s.sendall(struct.pack(">BxHi", 2, 1, 0))  # SetEncodings: raw only
    fb = bytearray(w * h * 3)

    def grab():
        s.sendall(struct.pack(">BBHHHH", 3, 0, 0, 0, w, h))
        got = 0
        while got < w * h:
            mtype = recvn(s, 1)[0]
            if mtype == 0:
                recvn(s, 1)
                nrect = struct.unpack(">H", recvn(s, 2))[0]
                for _ in range(nrect):
                    x, y, rw, rh, enc = struct.unpack(">HHHHi", recvn(s, 12))
                    if enc != 0:
                        raise RuntimeError(f"unexpected encoding {enc}")
                    data = recvn(s, rw * rh * 4)
                    for row in range(rh):
                        src = data[row * rw * 4:(row + 1) * rw * 4]
                        dst = ((y + row) * w + x) * 3
                        line = bytearray(rw * 3)
                        line[0::3], line[1::3], line[2::3] = src[2::4], src[1::4], src[0::4]
                        fb[dst:dst + rw * 3] = line
                    got += rw * rh
            elif mtype == 2:
                continue
            elif mtype == 3:
                recvn(s, 3)
                recvn(s, struct.unpack(">I", recvn(s, 4))[0])
            elif mtype == 1:
                recvn(s, 1)
                first, ncol = struct.unpack(">HH", recvn(s, 4))
                recvn(s, ncol * 6)
            else:
                raise RuntimeError(f"unknown message {mtype}")
        return sum(1 for i in range(0, len(fb), 3 * 97) if fb[i] or fb[i + 1] or fb[i + 2])

    def key(sym, down):
        s.sendall(struct.pack(">BBxxI", 4, 1 if down else 0, sym))

    def click(x, y):
        s.sendall(struct.pack(">BBHH", 5, 0, x, y))
        time.sleep(0.2)
        s.sendall(struct.pack(">BBHH", 5, 1, x, y))
        time.sleep(0.1)
        s.sendall(struct.pack(">BBHH", 5, 0, x, y))

    nonblack = 0
    for attempt in range(8):
        nonblack = grab()
        print(f"frame attempt {attempt}: non-black samples {nonblack}")
        if nonblack:
            break
        time.sleep(1)
    png(out, w, h, bytes(fb))
    print(f"frame saved {out} ({w}x{h})")
    # RFB_ACTIONS="click:350,405;sleep:2;key:65293;shot:name" drives the screen; shots go next to out.
    for act in filter(None, os.environ.get("RFB_ACTIONS", "").split(";")):
        verb, _, arg = act.partition(":")
        if verb == "click":
            x, y = (int(v) for v in arg.split(","))
            click(x, y)
            time.sleep(0.6)
        elif verb == "sleep":
            time.sleep(float(arg))
        elif verb == "key":
            key(int(arg), True); key(int(arg), False)
        elif verb == "shot":
            grab()
            png(os.path.join(os.path.dirname(out) or ".", arg + ".png"), w, h, bytes(fb))
            print("shot", arg)
    if os.environ.get("RFB_UNLOCK"):
        click(w // 2, h - 80)  # password field on the lock screen
        time.sleep(0.5)
        for ch in os.environ["RFB_UNLOCK"]:
            key(ord(ch), True); key(ord(ch), False)
        key(0xFF0D, True); key(0xFF0D, False)  # Return
        time.sleep(4)
        print("after unlock typing: non-black", grab())
        png(out.replace(".png", "-unlock.png"), w, h, bytes(fb))
    if os.environ.get("RFB_CONTROL") == "1":
        key(0xFFEB, True); key(0x20, True); key(0x20, False); key(0xFFEB, False)  # Command+Space
        time.sleep(2)
        print("after cmd+space: non-black", grab())
        png(out.replace(".png", "-spotlight.png"), w, h, bytes(fb))
        key(0xFF1B, True); key(0xFF1B, False)  # Escape
        time.sleep(1)
        click(60, h - 33)  # Finder in the Dock
        time.sleep(2)
        print("after dock click: non-black", grab())
        png(out.replace(".png", "-click.png"), w, h, bytes(fb))
    return 0


if __name__ == "__main__":
    sys.exit(main())
