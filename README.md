# aerospace-scratchpad

An Omarchy-style scratchpad for [AeroSpace](https://github.com/nikitabobko/AeroSpace):
windows you keep at hand, which open over whatever you are doing and go away again.

It also splits new and moved windows in alternating directions, and lets apps start on
a workspace of their own.

## Set up

You need an Apple silicon Mac, Home Manager with `programs.aerospace`, and AeroSpace
0.22.2 or newer. Add this repo as a flake input, import its `homeModules.default`, and
set:

```nix
programs.aerospace-scratchpad = {
  enable = true;
  modifier = "ctrl-alt-cmd"; # Super, in the tables below
  appWorkspaces = {
    "com.brave.Browser" = "2";
    "com.spotify.client" = "S"; # starts in the scratchpad
  };
};
```

This adds the keys Super + S, Super + backtick, Super + Tab and Super + Shift + 1 to 9 to yours. For an
app key that also finds windows in the scratchpad, bind
`exec-and-forget <path to aerospace-scratchpad> app 'Spotify'`. Allow AeroSpace in System
Settings > Privacy & Security > Accessibility. The scratchpad uses the same permission.

While it is open, it is a mode called `scratchpad`, with all your keys of `main`.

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
| A workspace key, also for the one you are on | | Closes, then goes there |
| An app key | The same | Selects its window, and closes for other apps |
| A new window from one of its apps | An ordinary window | Joins it |
| A new window from another app | An ordinary window | Closes |
| Super + arrows, with Shift to swap | Acts on the workspace | Stays inside it |
| Super + backtick | Brings floating windows to the front and selects the next one, then the tiled one | Selects its next window |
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

## Hidden windows

The menu bar shows the icon of each app with a window you cannot see on this workspace,
and nothing if there is none. Clicking an icon brings that window back, and closes the
scratchpad. A window counts as hidden if:

- other windows of the workspace leave less than a quarter of it visible. The open
  scratchpad does not count, as it covers the others only for a moment.
- it is minimized. AeroSpace stops listing those, so the program remembers where they
  were, until it restarts.
- its app is hidden with Command + H.

A menu bar manager such as Thaw may put the icons in its hidden section at first. Move
them to the visible one once.

The icons change once things have been quiet for a moment, so that they never hold up
a key.

## A locked screen

When the screen locks, macOS hides every window, which looks as if you closed them all.
AeroSpace remembers where they were and puts them back, one app at a time. For that:

- Windows that go away from more than one app at once, or all of them, count as hidden,
  not closed. Their apps are not starting when they come back.
- An open scratchpad waits for its windows, or until you do something else.
- Nothing may make AeroSpace forget where they were. `eval` does, so looking and
  single commands go without it.

## Code

| File | Does |
|---|---|
| `src/Rules.swift` | The scratchpad's state machine: an event and what is on screen in, actions out |
| `src/AppStarts.swift` | The state machine for where apps start |
| `src/Layout.swift` | How the open scratchpad's windows are arranged |
| `src/Hidden.swift` | Which windows you cannot see |
| `src/Commands.swift` | The actions as AeroSpace commands |
| `src/Program.swift` | Carries them out. The files above touch nothing themselves |
| `src/AeroSpace.swift` | Talks to AeroSpace through its socket |
| `src/Windows.swift` | Places windows through Accessibility |
| `src/MenuBar.swift` | The icons of hidden windows |
| `src/Launcher.swift` | Keeps it running, and reports problems |
| `tests/main.swift` | Each rule, then 24,000 random steps |
| `tests/FakeMac.swift` | Runs the commands on trees of windows like AeroSpace's, and checks what must always be true |
| `tests/on-screen/` | The same on real windows, see below |
| `commands.nix` | AeroSpace commands that the keys, the program and the tests share |
| `module.nix` | Keys, window rules and starting it, for Home Manager |

`nix flake check` builds it and runs the tests. To change a rule, change the table, the
test and the code together.

`nix run .#on-screen` tries the running scratchpad with real windows of TextEdit and
Dictionary. It takes over the screen for about two minutes, so it is not part of the
check. It needs AeroSpace on the path, and says what to close first.

## Limits

- Tested with AeroSpace 0.22.2 on one display. Several displays are untested.
- If the window used last on a workspace floats, AeroSpace adds a tiled one as another
  row or column instead of splitting.
- AeroSpace 0.22.2 can crash when it deletes an empty workspace. So that it does not,
  the module makes 1 to 9 and `S` persistent.
- When AeroSpace itself restarts, it puts all windows on the visible workspace.
- AeroSpace's socket is not a stable interface. If a new version changes it, a
  notification says so.
- Problems are written to `~/Library/Logs/aerospace-scratchpad.log`.

## License

[MIT](LICENSE)
