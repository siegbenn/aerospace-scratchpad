# AeroSpace commands that the keys, the program and the tests share.
rec {
  # A new window splits the focused one, alternating direction. A lone pair stays
  # side by side: `resize width +0` changes nothing, but fails when there is no
  # other window or group alongside.
  splitRow = "join-with left && (resize width +0 || layout h_tiles)";
  splitColumn = "join-with up";
  split =
    "(test %{window-layout} = h_tiles && ${splitRow})"
    + " || (test %{window-layout} = v_tiles && ${splitColumn})";

  # A moved window splits the same way. AeroSpace adds it at the end, but tiles a
  # floating window beside the last one used, so it floats for an instant.
  moveTo =
    workspace:
    "move-node-to-workspace --focus-follows-window --fail-if-noop ${workspace}"
    + " && test %{window-layout} ~= '^[hv]_'"
    + " && layout floating && layout tiling && (${split})";

  # Super + 1 to 9 while the scratchpad is open. Going to the workspace you are on
  # changes nothing, so this closes the scratchpad first.
  closeAndGo = workspace: "mode main && workspace ${workspace}";

  # What is on screen, for the program. See `AeroSpace.look`.
  look = builtins.concatStringsSep "; " [
    "list-modes --current"
    "list-workspaces --focused"
    "list-windows --focused --format %{window-id}"
    "list-windows --all --format '%{window-id} %{window-id-native} %{app-pid} %{workspace} %{window-layout} %{app-bundle-id}'"
  ];
}
