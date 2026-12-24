"""Tries the scratchpad on real windows, in a minute and a half. Hands off meanwhile.

The other tests use a model of AeroSpace. This one uses the running scratchpad, with
windows of TextEdit and Dictionary on workspaces 5 and 6. Yours in the scratchpad wait
on workspace 9 until it is done. It does not press keys, but has AeroSpace or the
scratchpad do what they do.
"""

import os
import re
import signal
import statistics
import subprocess
import sys
import tempfile
import time

APPS = ("TextEdit", "Dictionary")
passed = failed = 0


def sh(*command):
    return subprocess.run(command, capture_output=True, text=True).stdout.strip()


def aerospace(*arguments):
    return sh("aerospace", *arguments)


# The running scratchpad: its path, and the key that opens it.
running = re.search(r"^(\S+/aerospace-scratchpad) run (\S+)-s ", sh("ps", "-axo", "args"), re.M)
if not running:
    sys.exit("The scratchpad is not running.")
program, modifier = running.groups()


# MARK: Looking


class Window:
    def __init__(self, line):
        self.id, self.native, self.app, self.workspace, self.layout, title = line.split("|", 5)
        self.name = title.split(".")[0] if self.app == "TextEdit" else self.app


def windows():
    form = "%{window-id}|%{window-id-native}|%{app-name}|%{workspace}|%{window-layout}|%{window-title}"
    return [Window(l) for l in aerospace("list-windows", "--all", "--format", form).splitlines()]


def get(name):
    return next((w for w in windows() if w.app in APPS and w.name == name), None)


def mode():
    return aerospace("list-modes", "--current")


def workspace():
    return aerospace("list-workspaces", "--focused")


def selected():
    id = aerospace("list-windows", "--focused", "--format", "%{window-id}")
    return next((w.name for w in windows() if w.id == id), None)


# MARK: Doing


class Screen:
    """What one key changed: when it was done, and the windows, the front one first."""

    def __init__(self, output):
        lines = [l.split("|") for l in output.splitlines()]
        self.ms = int(lines[-1][0])
        rows = [w.split() for w in lines[-1][1:] if w]
        self.order = [r[0] for r in rows]
        self.frames = {r[0]: tuple(map(int, r[1:])) for r in rows}

    def in_front(self, names):
        """Whether all of them are visible and above everything else."""
        return set(self.order[: len(names)]) == set(names)


def command(key):
    if key == "s":  # does nothing in AeroSpace, the program hears of the key itself
        return [program, "toggle"]
    return [sh("which", "aerospace"), "trigger-binding", "--mode", mode(), f"{modifier}-{key}"]


def key(name):
    ours = [f"{w.native}:{w.name}" for w in windows() if w.app in APPS]
    return Screen(sh("watch", *ours, "--", *command(name)))


def key_on(window, name):
    """For keys that act on the selected window: never on one of yours."""
    select(window)
    if selected() != window:
        raise RuntimeError(f"{window} is not selected")
    return key(name)


def select(name):
    aerospace("focus", "--window-id", get(name).id)
    time.sleep(0.35)


def drag(name, x, y, width, height):
    """Like with the mouse: only the app and macOS know of it. macOS asks you once to
    allow this."""
    bounds = f"{x}, {y}, {x + width}, {y + height}"
    window = f'bounds of window "{name}.txt"'
    now = sh("osascript", "-e", f'tell application "TextEdit"\nset {window} to {{{bounds}}}\nget {window}\nend tell')
    if now != bounds:
        raise RuntimeError(f"{name} did not move: allow control of TextEdit, and try again")
    time.sleep(0.2)


def ours(screen):
    return {name: screen.frames.get(name) for name in "ab"}


def open_app(app, file=None):
    # -F: without the windows it had last time
    sh("open", "-F", "-a", app, *([file] if file else []))
    name = os.path.basename(file).split(".")[0] if file else app
    wait(lambda: get(name))
    time.sleep(0.7)


def wait(condition):
    end = time.time() + 8
    while not condition():
        if time.time() > end:
            raise RuntimeError("a window did not appear")
        time.sleep(0.1)


def check(rule, condition, info=""):
    global passed, failed
    passed, failed = passed + bool(condition), failed + (not condition)
    print("ok    " if condition else "FAILED", rule, "" if condition else info)


def timing(name, values, limit):
    middle = statistics.median(values)
    check(f"{name}: {middle:.0f} ms, at most {max(values)}", middle < limit, f"over {limit} ms")


# MARK: The checks


def opening():
    opened, closed, front = [], [], True
    for _ in range(10):
        screen = key("s")
        opened.append(screen.ms)
        front = front and screen.in_front(["a", "b"])
        closed.append(key("s").ms)
    check("each time it opens, its windows are in front", front)
    timing("opens", opened, 250)
    timing("closes", closed, 200)

    good = True
    for count in (2, 3, 4, 5) * 2:
        for _ in range(count):
            subprocess.run(command("s"))
        time.sleep(0.7)
        good = good and mode() == ("scratchpad" if count % 2 else "main")
        if count % 2:
            key("s")
    check("each press counts, however fast", good)


def arranging():
    key("s")
    drag("a", 60, 120, 420, 610)
    drag("b", 500, 300, 700, 380)
    key("s")
    base = ours(key("s"))
    check("windows stay where you put them, at that size",
          base == {"a": (60, 120, 420, 610), "b": (500, 300, 700, 380)}, base)
    key("s")
    key("6")
    check("also on another workspace", ours(key("s")) == base)
    key("5")
    key("s")
    for name in "aba":
        select(name)
    key("s")
    check("also after selecting them", ours(key("s")) == base)

    check("F fills the screen", key_on("a", "f").frames["a"][2] > base["a"][2] * 1.5)
    check("F again puts it back", ours(key_on("a", "f")) == base)
    grown = key_on("a", "equal").frames
    check("equal grows this one only", grown["a"][2] > base["a"][2] and grown["b"] == base["b"])
    key_on("a", "minus")
    check("minus shrinks", key_on("a", "minus").frames["a"][2] < base["a"][2])
    check("0 is the normal size", key_on("a", "0").frames["a"][2] > base["a"][2])
    drag("a", 60, 120, 420, 610)
    key_on("a", "right")
    check("arrows select inside it", selected() == "b" and mode() == "scratchpad")
    swapped = key_on("a", "shift-right").frames
    check("Shift + arrows swap, and keep the sizes",
          swapped["a"][0] > swapped["b"][0] and swapped["a"][2:] == base["a"][2:]
          and swapped["b"][2:] == base["b"][2:], (base, swapped))

    open_app("TextEdit", folder + "/c.txt")
    check("a new window joins it", get("c").layout == "floating" and mode() == "scratchpad")
    key("s")
    after = key("s").frames
    check("and the others stay", (after["a"], after["b"]) == (swapped["a"], swapped["b"]), after)
    key("s")
    check("closing puts all away", {get(n).workspace for n in "abc"} == {"S"} and mode() == "main")


def taking_out():
    key_on("Dictionary", "f")
    check("it opens over a full screen window", key("s").in_front(["a", "b", "c"]))
    key("s")
    key_on("Dictionary", "f")

    key("s")
    key_on("c", "t")
    check("T tiles a window here", get("c").layout == "h_tiles" and get("c").workspace == "5")
    check("and puts the others away", get("a").workspace == "S" and mode() == "main")
    key("s")
    key_on("b", "shift-6")
    check("Shift + 6 takes one there", get("b").workspace == "6" and workspace() == "6")


def workspaces():
    timing("switches workspace", [key(n).ms for n in "56565656"], 150)
    seen = set()
    for _ in range(4):
        key("shift-tab")
        seen.add(workspace())
    check("the next workspace is never S", "S" not in seen and len(seen) > 1, seen)

    good, times = True, []
    for to in "565656":
        aerospace("workspace", "5")
        time.sleep(0.3)
        key("s")
        screen = key(to)
        times.append(screen.ms)
        good = good and workspace() == to and mode() == "main" and get("a").workspace == "S"
    check("a workspace key closes it and goes there", good)
    timing("closes and goes there", times, 300)


def floating():
    aerospace("workspace", "5")
    # Out of the scratchpad, over a Dictionary that covers them.
    for name in ("a", "b", "c"):
        aerospace("move-node-to-workspace", "--window-id", get(name).id, "5")
        aerospace("layout", "--window-id", get(name).id, "floating")
    time.sleep(0.5)
    names = sorted("abc", key=lambda n: int(get(n).id))
    before = [(w.id, w.workspace, w.layout) for w in windows()]
    good = True
    for _ in range(3):
        select("Dictionary")
        for name in names:
            screen = key("backtick")
            good = good and screen.in_front(names) and selected() == name
        key("backtick")
        good = good and selected() == "Dictionary"
    check("backtick goes through the floating windows, and back", good)
    check("and moves nothing", before == [(w.id, w.workspace, w.layout) for w in windows()])


def icons():
    """Only you can judge these: menu bar managers such as Thaw may hide them."""
    for name in ("b", "c"):
        aerospace("close", "--window-id", get(name).id)
    select("Dictionary")
    select("a")
    time.sleep(0.6)
    picture("1-none")
    select("Dictionary")
    time.sleep(0.6)
    picture("2-covered")
    aerospace("macos-native-minimize", "--window-id", get("a").id)
    time.sleep(1)
    picture("3-minimized")
    print(f"       Look at {pictures}: only 2 and 3 show TextEdit's icon")


def picture(name):
    width = int(sh("osascript", "-l", "JavaScript", "-e",
                   "ObjC.import('AppKit'); $.NSScreen.mainScreen.frame.size.width"))
    sh("screencapture", "-x", "-R", f"{width // 2},0,{width // 2},33", f"{pictures}/{name}.png")


# MARK: Running them

busy = [w for w in windows() if w.app in APPS or w.workspace in ("5", "6")]
if busy or mode() != "main" or any(sh("pgrep", "-x", app) for app in APPS):
    sys.exit("First quit TextEdit and Dictionary, close the scratchpad, and empty workspaces 5 and 6.")

folder = tempfile.mkdtemp()
pictures = tempfile.mkdtemp(prefix="menu-bar-")
for file in "abc":
    open(f"{folder}/{file}.txt", "w").write(file)
before = workspace()
yours = [w.id for w in windows() if w.workspace == "S"]
try:
    for id in yours:
        aerospace("move-node-to-workspace", "--window-id", id, "9")
    aerospace("workspace", "5")
    key("s")
    check("nothing to open: stays closed", mode() == "main")
    open_app("Dictionary")
    for file in "ab":
        open_app("TextEdit", f"{folder}/{file}.txt")
    for file in "ab":
        key_on(file, "shift-s")
    for checks in (opening, arranging, taking_out, workspaces, floating, icons):
        checks()
finally:
    if mode() != "main":
        aerospace("mode", "main")
        time.sleep(0.5)
    # They were not running before.
    for app in APPS:
        for pid in sh("pgrep", "-x", app).split():
            os.kill(int(pid), signal.SIGTERM)
    for id in yours:
        aerospace("move-node-to-workspace", "--window-id", id, "S")
    aerospace("workspace", before)

print(f"{passed} passed, {failed} failed")
sys.exit(failed > 0)
