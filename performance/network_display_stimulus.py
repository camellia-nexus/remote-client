"""Draw a repeatable motion workload on the lab's private X11 display."""

import ctypes as c
import random
import sys
import time


x11 = c.CDLL("libX11.so.6")
display_type = c.c_void_p
gc_type = c.c_void_p
window_type = c.c_ulong


def bind(name, result, *arguments):
    function = getattr(x11, name)
    function.argtypes = arguments
    function.restype = result
    return function


open_display = bind("XOpenDisplay", display_type, c.c_char_p)
default_root = bind("XDefaultRootWindow", window_type, display_type)
create_gc = bind("XCreateGC", gc_type, display_type, window_type, c.c_ulong, c.c_void_p)
set_color = bind("XSetForeground", c.c_int, display_type, gc_type, c.c_ulong)
fill = bind(
    "XFillRectangle", c.c_int, display_type, window_type, gc_type,
    c.c_int, c.c_int, c.c_uint, c.c_uint,
)
flush = bind("XFlush", c.c_int, display_type)


def main():
    display = open_display(None)
    if not display:
        raise RuntimeError("could not open the virtual X11 display")
    root = default_root(display)
    gc = create_gc(display, root, 0, None)
    rng = random.Random(4200)
    tiles = [(x, y) for y in range(0, 540, 30) for x in range(0, 960, 32)]
    scene = sys.argv[1] if len(sys.argv) > 1 else "stress"
    for x, y in tiles:
        set_color(display, gc, ((x * 266 + y * 1211) ^ 0x253448) & 0xFFFFFF)
        fill(display, root, gc, x, y, 32, 30)
    if scene == "panel":
        tiles = [(x, y) for x, y in tiles if 64 <= x < 256 and 60 <= y < 180]
    elif scene == "office":
        tiles = [(x, y) for x, y in tiles if 64 <= x < 352 and 60 <= y < 270]
    next_frame = time.monotonic()
    while True:
        for x, y in tiles:
            set_color(display, gc, rng.getrandbits(24))
            fill(display, root, gc, x, y, 32, 30)
            set_color(display, gc, rng.getrandbits(24))
            fill(display, root, gc, x + 3, y + 3, 24, 17)
        flush(display)
        next_frame += 1 / 30
        time.sleep(max(0, next_frame - time.monotonic()))


if __name__ == "__main__":
    main()
