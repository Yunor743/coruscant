# YaraForge: curated, quality-scored YARA rule packs published on each release
# (core / extended / full). Data-only derivation: extracts the rule files to
# $out/share/yara-forge/<pack>/.
{
  lib,
  stdenvNoCC,
  fetchurl,
  unzip,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "yara-forge-rules";
  version = "20261108";

  src = fetchurl {
    url = "https://github.com/YARAHQ/yara-forge/releases/download/${finalAttrs.version}/yara-forge-rules-full.zip";
    hash = "sha256-Ekjo4SFiXqzz63902CVIZhKw1e2cKWWVSNN6f79hZwQ=";
  };

  nativeBuildInputs = [ unzip ];

  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/yara-forge
    cp -r . $out/share/yara-forge/full
    runHook postInstall
  '';

  meta = {
    description = "YaraForge curated YARA rule packs (full pack)";
    homepage = "https://github.com/YARAHQ/yara-forge";
    license = lib.licenses.asl20;
    platforms = lib.platforms.all;
  };
})
