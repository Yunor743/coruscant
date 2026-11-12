# EZ Tools: Eric Zimmerman's DFIR command-line suite.
#
# Upstream distribution (2026): GitHub repo EricZimmerman/tools is gone; each
# tool has its own repo with releases but WITHOUT binary assets. Binaries are
# served from https://download.ericzimmermanstools.com:
#   - <Tool>.zip       : .NET 10 self-contained win-x64 single-file .exe
#   - net/<Tool>.zip   : .NET 10 framework-dependent build (Tool.dll +
#                        Tool.runtimeconfig.json + a Windows launcher .exe)
# There are NO Linux assets upstream (probed linux/, Linux/, lin/, -linux.zip,
# _linux.zip paths: all 404). The framework-dependent Tool.dll is however
# managed IL and runs cross-platform under the .NET runtime.
#
# This derivation ships every CLI tool's net/<Tool>.zip payload: the DLL and
# runtimeconfig go to $out/lib/eztools/<Tool>/, the Windows launcher .exe is
# dropped, and a $out/bin/<lowercase-name> wrapper execs
#   dotnet <dll> "$@"
# Data folders shipped inside the zips (e.g. RECmd/BatchExamples,
# EvtxECmd/Maps) are preserved next to the DLL so tools find them.
{
  lib,
  stdenvNoCC,
  fetchurl,
  unzip,
  makeWrapper,
  dotnetCorePackages,
}:

let
  dotnet = dotnetCorePackages.runtime_10_0;

  # CLI tools only (GUI tools like RegistryExplorer/MFTExplorer are excluded).
  tools = {
    AmcacheParser = "sha256-3WDP4l81YO5IeOuGTiZjA4VetmCtqaOiZb+QYksPSBo=";
    AppCompatCacheParser = "sha256-pnBRVq0W0zFjyth2dLa0yM7+aAFdtxG64VNyAHMmLOk=";
    bstrings = "sha256-AB70AwoiPnSmknRZCEB5BQ+Xi6oalxmcKIBHuT0iXHc=";
    EvtxECmd = "sha256-79Wz35pSb61+LypiiRH224BVPj4EaMrvj56aSZJstdA=";
    JLECmd = "sha256-WGe5ED5m7hYM6eTpO1sM0Vrjdmg6iVA8s/ldL9ws1uI=";
    LECmd = "sha256-79hbpmlKSquJEhZT16VRL1RAZEjqvHtWnTZO2ffbLyo=";
    MFTECmd = "sha256-85DOkHf5a880Vhp1yCkz8hQD+j5f2km8tzml3afN3Uc=";
    PECmd = "sha256-nnHIUpD1GK9T25koVSwjRKEwyYS/RFHg7BWOXC+A8QU=";
    RBCmd = "sha256-4IQgRA59gdpKoPhXSMq1TD8tT6z/f/449DvKyEsxyjs=";
    RecentFileCacheParser = "sha256-S34bt8ZO5mjeNNtHIsNdPoNeeCK4pQpYYZl8srdGJyM=";
    RECmd = "sha256-3N8y9bdXM8WnzW2fyXVyyEZrEc25z7Tqp9VkFsbh2uk=";
    rla = "sha256-2AmizzBU5QPYTL+yZZdD+DZCkt0Ht93U4pa9SjLvoKo=";
    SBECmd = "sha256-rrZkt0FrLVJ7ori53yGdgA5m5SNHh7NfB4ZDYKJhuEE=";
    SrumECmd = "sha256-EMNqrkXlvoVgcOGSRT/8t6OPdcrLinSip3CFuRknGB4=";
    SumECmd = "sha256-IcRIg/GRCKrPSequsG/f26aKMCiQzPWkZctv4li2W0M=";
    VSCMount = "sha256-L9n4w+Ljj25uuJmOqe4sIIw/P1xnQUZ752gyaO5xWso=";
    WxTCmd = "sha256-CgwFXuRnvWgA5DAN3ltlDyjBHnRHIFNE/Tu80AgyvA4=";
    iisGeolocate = "sha256-VnSgvhOFLd+/uLGIAoUQZUvjd3KFlwZsBNe5udK+FFA=";
  };

  installTool = name: hash: ''
    tmp=$(mktemp -d)
    unzip -q -o ${fetchurl {
      url = "https://download.ericzimmermanstools.com/net/${name}.zip";
      inherit hash;
    }} -d $tmp
    # some zips have a single top-level directory (e.g. RECmd/, EvtxeCmd/)
    if [ -d "$tmp"/* ]; then
      tmp=$(echo $tmp/*)
    fi
    mkdir -p $out/lib/eztools/${name}
    cp -r $tmp/. $out/lib/eztools/${name}/
    rm -rf $out/lib/eztools/${name}/*.exe
    makeWrapper ${dotnet}/bin/dotnet $out/bin/${lib.toLower name} \
      --add-flags "$out/lib/eztools/${name}/${name}.dll"
  '';
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "eztools";
  version = "2026-10-29";

  nativeBuildInputs = [
    unzip
    makeWrapper
  ];

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin $out/lib/eztools
  '' + lib.concatStrings (lib.mapAttrsToList installTool tools) + ''
    runHook postInstall
  '';

  meta = {
    description = "Eric Zimmerman's EZ Tools DFIR command-line suite (EvtxECmd, MFTECmd, PECmd, LECmd, RECmd, bstrings, ...)";
    homepage = "https://ericzimmerman.github.io/";
    # Freeware, closed source (binaries only, no explicit license text).
    license = lib.licenses.unfreeRedistributable;
    sourceProvenance = with lib.sourceTypes; [ binaryBytecode ];
    platforms = [ "x86_64-linux" ];
  };
})
