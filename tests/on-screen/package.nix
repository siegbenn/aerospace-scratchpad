# Runs with `nix run .#on-screen`.
{
  writeShellApplication,
  runCommand,
  python3,
  swift,
  apple-sdk_27,
}:
let
  watch =
    runCommand "watch"
      {
        nativeBuildInputs = [ swift ];
        buildInputs = [ apple-sdk_27 ];
      }
      ''
        mkdir -p $out/bin
        cp ${./watch.swift} main.swift
        swiftc -O -swift-version 5 main.swift -o $out/bin/watch
      '';
in
# `aerospace` is the one that is running, from your own PATH.
writeShellApplication {
  name = "on-screen";
  runtimeInputs = [ watch ];
  text = "exec ${python3}/bin/python3 ${./main.py}";
}
