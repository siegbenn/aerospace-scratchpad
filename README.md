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

"Selected" means in any way: a click, an app key, the Dock or Command + Tab.

| What happens | Closed | Open |
|---|---|---|
| Super + S | Opens, unless it is empty | Closes |
| One of its windows is selected | Opens with that window in front | Selects it |
| A window behind it is selected | | Closes |
| Another workspace is selected | | Closes, then goes there |
| An app key | Opens if the app only has windows in it, otherwise goes to the app | The same, and closes for other apps |
| A new window from one of its apps | An ordinary window | Joins it |
| A new window from another app | An ordinary window | Closes |
| Super + arrows, with Shift to swap | Acts on the workspace | Stays inside it |
| Super + F, J, minus, equal, 0 | Acts on the workspace | Fill, turn, shrink, grow, normal size |
| Super + T, Super + Shift + 1 to 9 | Acts on the workspace | Tiles the window here or there, and closes |
| Super + Shift + S | Adds the window, and stays here | Sends the window back; closes after the last one |
| Its last window is closed | | Closes |

Windows keep their order, and the last one used is selected again. Super + Tab
never leads to `S`.

## Code

| File | Does |
|---|---|
| `Rules.swift` | The state machine: an event and what is on screen in, actions out. It touches nothing itself |
| `Program.swift` | Carries out the actions |
| `AeroSpace.swift` | Talks to AeroSpace through its socket |
| `Windows.swift` | Places windows through Accessibility |
| `Launcher.swift` | Keeps it running, and reports problems |
| `tests/main.swift` | Every rule above, then 24,000 random steps after which what must always be true is checked |

The tests run whenever the package is built, so also in `just check`. To change a
rule, change the table, the test and `Rules.swift` together.

## Limits

- Tested with AeroSpace 0.22.2 on one display. Several displays are untested.
- AeroSpace's socket is not a stable interface. If a new version changes it, a
  notification says so.
- Problems are written to `~/Library/Logs/aerospace-scratchpad.log`.
