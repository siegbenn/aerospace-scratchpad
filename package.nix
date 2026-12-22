{
  lib,
  stdenv,
  swift,
  apple-sdk_27,
  aerospace,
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
  postPatch = ''
    substituteInPlace AeroSpace.swift --replace-fail @aerospace@ ${lib.getExe aerospace}
  '';
  buildPhase = ''
    runHook preBuild
    swiftc -O -swift-version 5 *.swift -o aerospace-scratchpad
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -D aerospace-scratchpad -t $out/bin
    runHook postInstall
  '';
  meta.mainProgram = "aerospace-scratchpad";
}
