{
  lib,
  stdenv,
  swift,
  apple-sdk_27,
}:
stdenv.mkDerivation {
  pname = "aerospace-scratchpad";
  version = "1.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.fileFilter (file: file.hasExt "swift") ./.;
  };
  nativeBuildInputs = [ swift ];
  buildInputs = [ apple-sdk_27 ];
  buildPhase = ''
    runHook preBuild
    swiftc -O -swift-version 5 *.swift -o aerospace-scratchpad
    runHook postBuild
  '';
  # The window rules. See README.md.
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    swiftc -O -swift-version 5 -o run-tests \
      Rules.swift AppStarts.swift Layout.swift Commands.swift tests/*.swift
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
