# SigmaHQ/sigma: the main community Sigma detection-rules repository.
# Data-only derivation: rules land in $out/share/sigma-rules.
{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "sigma-rules";
  version = "unstable-2026-11-10";

  src = fetchFromGitHub {
    owner = "SigmaHQ";
    repo = "sigma";
    rev = "d7c9da10c170a6988d68ebdf2c9f7bd8782b7c55";
    hash = "sha256-YK2ElC/RrO/SixF/kDEsxqbhoz970wAEmS25iC2U0j8=";
  };

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share
    cp -r $src/rules $out/share/sigma-rules
    runHook postInstall
  '';

  meta = {
    description = "Main Sigma detection rules repository (SigmaHQ)";
    homepage = "https://github.com/SigmaHQ/sigma";
    # Detection Rule License 1.1 (free, commercial use allowed; not in nixpkgs' license list).
    license = {
      shortName = "drl11";
      fullName = "Detection Rule License 1.1";
      url = "https://github.com/SigmaHQ/sigma/blob/master/LICENSE.Detection.Rules.md";
      free = true;
      redistributable = true;
    };
    platforms = lib.platforms.all;
  };
})
