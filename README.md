# aerospace-scratchpad

An Omarchy-style scratchpad for [AeroSpace](https://github.com/nikitabobko/AeroSpace):
windows you keep at hand, which open over whatever you are doing and go away again. They
are not tiled: each comes back where you put it, at the size you gave it.

It also:

- splits new and moved windows in alternating directions, instead of adding columns
- lets apps start on a workspace of their own, or in the scratchpad
- shows the icons of apps with a window you cannot see in the menu bar
- brings floating windows back to the front with a key

It is not part of AeroSpace or [Omarchy](https://omarchy.org).

## Set up

You need:

- an Apple silicon Mac
- [Home Manager](https://github.com/nix-community/home-manager), as a flake
- AeroSpace 0.22.2 or newer. nixpkgs 26.11 has an older one, see below

Add the input to your `flake.nix`. It needs nixpkgs 26.11 or newer:

```nix
inputs.aerospace-scratchpad.url = "github:siegbenn/aerospace-scratchpad";
inputs.aerospace-scratchpad.inputs.nixpkgs.follows = "nixpkgs";
```

Then use it in your Home Manager configuration. `inputs` has to be in its
`extraSpecialArgs`:

```nix
{ config, inputs, lib, ... }:
let
  super = "ctrl-alt-cmd"; # what you hold for the keys
  scratchpad = lib.getExe config.programs.aerospace-scratchpad.package;
in
{
  imports = [ inputs.aerospace-scratchpad.homeModules.default ];

  programs.aerospace-scratchpad = {
    enable = true;
    modifier = super;
    # Optional: where apps start. `aerospace list-apps` shows their identifiers.
    appWorkspaces = {
      "com.apple.Safari" = "2";
      "com.apple.Music" = "S"; # the scratchpad
    };
  };

  programs.aerospace = {
    enable = true;
    launchd.enable = true;
    settings = {
      config-version = 2;
      # Your own keys, such as these
      mode.main.binding = {
        "${super}-1" = "workspace 1";
        "${super}-2" = "workspace 2";
        "${super}-left" = "focus left";
        "${super}-right" = "focus right";
        "${super}-t" = "layout floating tiling";
        # An app key that also finds windows in the scratchpad
        "${super}-m" = "exec-and-forget ${scratchpad} app 'Music'";
      };
    };
  };
}
```

Last, allow AeroSpace in System Settings > Privacy & Security > Accessibility. The
scratchpad uses the same permission.

<details>
<summary>AeroSpace 0.22.2 with nixpkgs 26.11</summary>

This uses the official release. It needs `pkgs` among the arguments at the top:

```nix
programs.aerospace.package = pkgs.aerospace.overrideAttrs (_: {
  version = "0.22.2-Beta";
  src = pkgs.fetchzip {
    url = "https://github.com/nikitabobko/AeroSpace/releases/download/v0.22.2-Beta/AeroSpace-v0.22.2-Beta.zip";
    hash = "sha256-PbgebZC5nGBblF8GXYKSwKXoHVmeGRRuc/ts4+gpLcE=";
  };
  dontFixup = true; # keeps the signature macOS ties the permission to
});
```

</details>

## Keys

Super is the `modifier` you set. These keys are added to yours:

| Keys | Do |
|---|---|
| Super + S | Open or close the scratchpad |
| Super + Shift + S | Send the window there, or back |
| Super + Shift + 1 to 9 | Go to a workspace and take the window along |
| Super + Tab | Last workspace. With Shift, the next one in use |
| Super + backtick | Bring floating windows to the front, and select the next one |

While the scratchpad is open, these act on its windows. Otherwise they do what you set:

| Keys | Do |
|---|---|
| Super + arrows | Select a window. With Shift, change places with it |
| Super + F | Fill the screen, or go back |
| Super + minus, equal, 0 | Shrink or grow the window, or give it the normal size in the middle |
| Super + T | Take the window out, and tile it here |
| Super + 1 to 9 | Close the scratchpad and go to a workspace |

## Rules

The windows wait on a workspace of their own, `S`, which is never shown by itself.
The scratchpad is in one of two states:

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Open: Super + S, or one of its windows is selected
    Open --> Closed: Super + S, or something else is selected
    Open --> Open: move, add or remove windows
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
| Super + F, minus, equal, 0 | Acts on the workspace | Fill, shrink, grow, normal size, for that window only |
| You move or resize a window | | It stays that way |
| Super + T, Super + Shift + 1 to 9 | Acts on the workspace | Tiles the window here or there, and closes |
| Super + Shift + S | Adds the window, and stays here | Sends the window back; closes after the last one |
| Its last window is closed | | Closes |

The last window used is selected again, in front of the others. Super + Tab never leads
to `S`.

### Where its windows are

- A window stays where you put it, at the size you gave it: when the scratchpad closes,
  on any workspace, and after a restart of the program. Nothing that happens to one
  window moves another.
- A window you send there keeps its size, up to 84% of the screen, and starts in the
  middle. If another one is there already, it goes a little to the side.
- A window that joins stays where its app opened it.
- Closing the scratchpad or selecting another window ends Super + F, and the window goes
  back to where it was. Moving it with the mouse ends it too, and it stays there.
- A window that would be out of reach, because the screen was larger before, comes to the
  middle.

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
| `src/Layout.swift` | Where the scratchpad's windows are |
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
Dictionary. It takes over the screen for about a minute and a half, so it is not
part of the check. It needs AeroSpace on the path, and says what to close first.

## Limits

- Tested with AeroSpace 0.22.2 and macOS 27.3 on one display. Several displays are untested.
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
