# Agent guide

A scratchpad for AeroSpace, written in Swift and built with Nix. Keep it small.

- Window rules: only in `src/Rules.swift` and `src/AppStarts.swift`, which decide and
  touch nothing. Change the README and `tests/main.swift` along with them.
- AeroSpace commands that the keys, the program and the tests share: only in
  `commands.nix`.
- Keys and AeroSpace settings: `module.nix`.
- `git add` new files before building. Nix ignores untracked files.

Before saying a change is done, run `nix fmt` and `nix flake check`, which runs the
tests. They use a model of AeroSpace, so also try the change on real windows: run
the new version from the user's own configuration, with `just try` if it has that, and
then `nix run .#on-screen`. Both take over the user's screen, so ask first.
