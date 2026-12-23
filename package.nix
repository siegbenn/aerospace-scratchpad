{
  lib,
  stdenv,
  swift,
  apple-sdk_27,
}:
let
  commands = import ./commands.nix;
in
stdenv.mkDerivation {
  pname = "aerospace-scratchpad";
  version = "1.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./src
      ./tests/main.swift
      ./tests/FakeMac.swift
    ];
  };
  nativeBuildInputs = [ swift ];
  buildInputs = [ apple-sdk_27 ];
  buildPhase = ''
    runHook preBuild
    swiftc -O -swift-version 5 src/*.swift -o aerospace-scratchpad
    runHook postBuild
  '';
  # The window rules. See README.md.
  doCheck = true;
  env = {
    SPLIT = commands.split;
    MOVE = commands.moveTo "WORKSPACE";
    GO = commands.closeAndGo "WORKSPACE";
  };
  checkPhase = ''
    runHook preCheck
    swiftc -O -swift-version 5 -o run-tests \
      src/{Rules,AppStarts,Layout,Commands,Hidden}.swift tests/*.swift
    ./run-tests
    runHook postCheck
  '';
  installPhase = ''
    runHook preInstall
    install -D aerospace-scratchpad -t $out/bin
    runHook postInstall
  '';
  meta = {
    description = "Omarchy-style scratchpad for AeroSpace";
    license = lib.licenses.mit;
    platforms = [ "aarch64-darwin" ];
    mainProgram = "aerospace-scratchpad";
  };
}
