"""remote.py — drive Monado's REMOTE driver (patched: REMOTE_CONTROLLER=touch|touch_plus|index, REMOTE_NO_PALM=1).

Monado's r_hub listens on 127.0.0.1:4242 and reads `struct r_remote_data` packets (376 bytes, layout measured from
monado/src/xrt/drivers/remote/r_interface.h with a sizeof/offsetof probe). One TCP connection; we stream the whole
state at ~120 Hz from a thread, tests just mutate `Remote.head / .ctrl[0|1]`.

Poses are in Monado's tracking space = OpenXR stage/local-floor for the remote builder (y up, -z forward), metres.
Field mapping when the device presents as Oculus Touch / Touch Plus (my patch):
  a_click/a_touch -> X (left) / A (right)     b_click/b_touch -> Y / B
  system_click    -> MENU (left) / SYSTEM (right)
  trackpad_touch  -> THUMBREST touch           trigger_value/touch, squeeze_value, thumbstick xy/click/touch as named
"""
import math
import socket
import struct
import threading
import time

HEADER = b"mndrmt3\0"
BOOLS = ["hand_tracking_active", "active", "system_click", "system_touch", "a_click", "a_touch", "b_click", "b_touch",
         "trigger_click", "trigger_touch", "thumbstick_click", "thumbstick_touch", "trackpad_touch"]


def quat_axis_angle(axis, deg):
    x, y, z = axis
    n = math.sqrt(x * x + y * y + z * z) or 1.0
    s = math.sin(math.radians(deg) / 2.0)
    return (x / n * s, y / n * s, z / n * s, math.cos(math.radians(deg) / 2.0))


def quat_mul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by,
            aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw,
            aw * bw - ax * bx - ay * by - az * bz)


class Ctrl:
    def __init__(self, pos):
        self.pos = list(pos)
        self.rot = (0.0, 0.0, 0.0, 1.0)      # x y z w
        self.lin = [0.0, 0.0, 0.0]
        self.ang = [0.0, 0.0, 0.0]
        self.curl = [0.0] * 5
        self.trigger = 0.0
        self.squeeze = 0.0
        self.force = 0.0
        self.stick = [0.0, 0.0]
        self.pad_force = 0.0
        self.pad = [0.0, 0.0]
        self.b = {k: False for k in BOOLS}
        self.b["active"] = True

    def pack(self):
        out = struct.pack("<4f3f", *self.rot, *self.pos)
        out += struct.pack("<3f3f", *self.lin, *self.ang)
        out += struct.pack("<5f", *self.curl)
        out += struct.pack("<3f2ff2f", self.trigger, self.squeeze, self.force, *self.stick, self.pad_force, *self.pad)
        out += bytes(int(self.b[k]) for k in BOOLS) + b"\0\0\0"
        assert len(out) == 120, len(out)
        return out


class Remote:
    def __init__(self, host="127.0.0.1", port=4242, hz=120.0):
        self.head_pos = [0.0, 1.62, 0.0]       # = a 1.74 m player's eyes (profile default height × 0.935)
        self.head_rot = (0.0, 0.0, 0.0, 1.0)
        # resting hands: in front of the hips, 25 cm apart (stage space)
        self.ctrl = [Ctrl([-0.22, 1.05, -0.25]), Ctrl([0.22, 1.05, -0.25])]
        self._lock = threading.Lock()
        self._stop = False
        self.sock = None
        for _ in range(50):
            try:
                self.sock = socket.create_connection((host, port), timeout=2)
                break
            except OSError:
                time.sleep(0.2)
        if self.sock is None:
            raise RuntimeError("monado remote hub not reachable on %s:%d" % (host, port))
        self.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.dt = 1.0 / hz
        self.t = threading.Thread(target=self._run, daemon=True)
        self.t.start()

    def pack(self):
        fov = struct.pack("<4f", -0.8, 0.8, 0.8, -0.8)
        view = fov + struct.pack("<4f3f", 0, 0, 0, 1, 0, 0, 0) + b"\0" * 4
        head = view * 2 + struct.pack("<4f3f", *self.head_rot, *self.head_pos) + b"\0" * 4    # per_view_data_valid=false
        assert len(head) == 128
        data = HEADER + head + self.ctrl[0].pack() + self.ctrl[1].pack()
        assert len(data) == 376
        return data

    def _run(self):
        while not self._stop:
            with self._lock:
                d = self.pack()
            try:
                self.sock.sendall(d)
            except OSError:
                return
            time.sleep(self.dt)

    def edit(self):
        return self._lock

    def close(self):
        self._stop = True
        time.sleep(0.05)
        try:
            self.sock.close()
        except OSError:
            pass
