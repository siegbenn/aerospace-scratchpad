# aerospace-scratchpad

An Omarchy-style scratchpad for [AeroSpace](https://github.com/nikitabobko/AeroSpace):
windows you keep at hand, which open over whatever you are doing and go away again.

## Rules

The windows wait on a workspace of their own, `S`, which is never shown by itself.
The scratchpad is in one of two states:

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Open: Super + S, or one of its windows is selected
    Open --> Closed: Super + S, or something else is selected
    Open --> Open: arrange, add or remove windows
```

| State | Windows | AeroSpace mode | Menu bar |
|---|---|---|---|
| Closed | All on `S` | `main` | `1` |
| Open | Floating on the current workspace, in front of its own windows | `scratchpad` | `(S) 1` |

"Selected" means in any way: a click, an app key, the Dock or Command + Tab. But an app
that also has a window on a workspace goes to that one, and only Super + S opens the
scratchpad. macOS remembers one window per app, and it is often the wrong one.

| What happens | Closed | Open |
|---|---|---|
| Super + S | Opens, unless it is empty | Closes |
| One of its windows is selected | Opens with it in front, if its app has no window elsewhere | Selects it |
| A window behind it is selected | | Closes |
| Another workspace is selected | | Closes, then goes there |
| An app key | The same | Selects its window, and closes for other apps |
| A new window from one of its apps | An ordinary window | Joins it |
| A new window from another app | An ordinary window | Closes |
| Super + arrows, with Shift to swap | Acts on the workspace | Stays inside it |
| Super + F, J, minus, equal, 0 | Acts on the workspace | Fill, turn, shrink, grow, normal size |
| Super + T, Super + Shift + 1 to 9 | Acts on the workspace | Tiles the window here or there, and closes |
| Super + Shift + S | Adds the window, and stays here | Sends the window back; closes after the last one |
| Its last window is closed | | Closes |

Windows keep their order, and the last one used is selected again. Super + Tab
never leads to `S`.

## Where apps start

An app can have a workspace to start on, or `S` to start in the scratchpad. Each such
app is in one of three states:

```mermaid
stateDiagram-v2
    [*] --> Absent
    Absent --> Starting: its first window appears
    Starting --> Settled: 3 seconds later
    Starting --> Absent: its last window is gone
    Settled --> Absent: its last window is gone
```

| State | A new window |
|---|---|
| Starting | Goes to the app's workspace, however many there are |
| Settled | Opens where you are |

You go along if you are waiting for the app, and stay if it opens in the background.
Its app key goes to the workspace first and then opens the app. After a restart of
the scratchpad, apps that are open count as settled.

## Which rule applies

Each window follows one rule, the first that fits:

1. A window of a starting app goes to its workspace, or into the scratchpad for `S`.
   If the scratchpad is open there, the window stays behind it.
2. A new window from an app in the open scratchpad joins it.
3. Any other window is yours. It is never moved.

Every window that gets tiled also splits the one used last. The rules have no way to
move a window without that, because AeroSpace would add it as another column.

## Code

| File | Does |
|---|---|
| `Rules.swift` | The scratchpad's state machine: an event and what is on screen in, actions out |
| `AppStarts.swift` | The state machine for where apps start |
| `Layout.swift` | How the open scratchpad's windows are arranged |
| `Commands.swift` | The actions as AeroSpace commands |
| `Program.swift` | Carries them out. The files above touch nothing themselves |
| `AeroSpace.swift` | Talks to AeroSpace through its socket |
| `Windows.swift` | Places windows through Accessibility |
| `Launcher.swift` | Keeps it running, and reports problems |
| `tests/main.swift` | Each rule, then 24,000 random steps |
| `tests/FakeMac.swift` | Runs the commands on trees of windows like AeroSpace's, and checks what must always be true |

The tests run whenever the package is built, so also in `just check`. To change a
rule, change the table, the test and the code together. `run-tests <number>` tries
other random steps.

## Limits

- Tested with AeroSpace 0.22.2 on one display. Several displays are untested.
- If the window used last on a workspace floats, AeroSpace adds a tiled one as another
  row or column instead of splitting.
- When AeroSpace itself restarts, it puts all windows on the visible workspace.
- AeroSpace's socket is not a stable interface. If a new version changes it, a
  notification says so.
- Problems are written to `~/Library/Logs/aerospace-scratchpad.log`.
