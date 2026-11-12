# kunai: eBDF/eBPF-based threat hunting / event monitoring tool for Linux.
# Upstream ships a raw static-pie binary (musl) as the release asset; no tarball.
{
  lib,
  stdenvNoCC,
  fetchurl,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "kunai";
  version = "0.6.2";

  src = fetchurl {
    url = "https://github.com/kunai-project/kunai/releases/download/v${finalAttrs.version}/kunai-amd64";
    hash = "sha256-z81+41lOETYpDvMyfxtb/lUK8M2k/fXOpGZFJUs9q6M=";
  };

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 $src $out/bin/kunai
    runHook postInstall
  '';

  meta = {
    description = "Threat-hunting and event monitoring tool using eBPF (static Linux binary)";
    homepage = "https://github.com/kunai-project/kunai";
    license = lib.licenses.gpl3Only;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "kunai";
  };
})
