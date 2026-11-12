# Yamato-Security hayabusa: Windows event log fast forensics (Rust binary).
# nixpkgs "hayabusa" attr is an unrelated tool, so we ship the upstream release
# tarball directly. Note: upstream ships .zip files since v4.x.
{
  lib,
  stdenv,
  fetchurl,
  unzip,
  zlib,
  autoPatchelfHook,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "hayabusa";
  version = "4.4.0";

  src = fetchurl {
    url = "https://github.com/Yamato-Security/hayabusa/releases/download/v${finalAttrs.version}/hayabusa-${finalAttrs.version}-lin-x64-gnu.zip";
    hash = "sha256-EAfEPJ0DRzx5bDldTUPXHD+zTRYNX76ZE031VpNEZPE=";
  };

  nativeBuildInputs = [
    unzip
    autoPatchelfHook
  ];
  buildInputs = [
    stdenv.cc.cc.lib
    zlib
  ];

  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/hayabusa $out/bin
    cp -r . $out/share/hayabusa/
    install -Dm755 hayabusa-4.4.0-lin-x64-gnu $out/share/hayabusa/hayabusa
    ln -s $out/share/hayabusa/hayabusa $out/bin/hayabusa
    runHook postInstall
  '';

  meta = {
    description = "Windows event log fast forensics timeline generator and threat hunting tool";
    homepage = "https://github.com/Yamato-Security/hayabusa";
    license = lib.licenses.agpl3Only;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "hayabusa";
  };
})
