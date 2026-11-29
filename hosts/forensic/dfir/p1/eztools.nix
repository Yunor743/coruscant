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
#
# NOTE on hashes: upstream re-publishes the SAME URL (net/<Tool>.zip) on every
# tool release and publishes no checksums or versioned URLs, so pinning a
# sha256 here breaks the build every time upstream updates (fetchurl without a
# hash is not an option either: it still builds a fixed-output derivation with
# a dummy sha256 that fails on any real content, and sandbox-free/ca-derivation
# workarounds all require host nix.conf changes, which this flake must not
# need). The zips are therefore fetched with builtins.fetchurl WITHOUT a hash,
# at EVALUATION time (the nix CLI downloads them, not the sandboxed builder):
# nix caches the download and revalidates it (tarball-ttl), so the build never
# breaks when upstream refreshes the binaries and picks the newest release up.
# Consequence: evaluating the forensic host needs --impure (pure eval rejects
# hashless fetches):
#   nix run --impure github:Yunor743/coruscant#forensic
# Bit-level reproducibility is traded for maintenance-free builds, the right
# trade-off for mutable, closed-source, unfreeRedistributable binaries.
{
  lib,
  stdenvNoCC,
  unzip,
  makeWrapper,
  dotnetCorePackages,
}:

let
  dotnet = dotnetCorePackages.runtime_10_0;

  # Downloaded at eval time by the nix CLI (impure), cached and revalidated.
  # builtins.currentSystem only exists in impure mode: fail with an actionable
  # message instead of nix's bare "fetchurl requires a 'sha256' argument".
  fetchZip = name:
    if !(builtins ? currentSystem) then
      throw "coruscant forensic: EZ Tools are fetched without a hash (mutable upstream URLs); evaluate with --impure, e.g. `nix run --impure github:Yunor743/coruscant#forensic`"
    else
      builtins.fetchurl {
        url = "https://download.ericzimmermanstools.com/net/${name}.zip";
      };

  # CLI tools only (GUI tools like RegistryExplorer/MFTExplorer are excluded).
  tools = [
    "AmcacheParser"
    "AppCompatCacheParser"
    "bstrings"
    "EvtxECmd"
    "JLECmd"
    "LECmd"
    "MFTECmd"
    "PECmd"
    "RBCmd"
    "RecentFileCacheParser"
    "RECmd"
    "rla"
    "SBECmd"
    "SrumECmd"
    "SumECmd"
    "VSCMount"
    "WxTCmd"
    "iisGeolocate"
  ];

  installTool = name: ''
    tmp=$(mktemp -d)
    unzip -q -o ${fetchZip name} -d $tmp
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
  version = "2026-11-29";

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
  '' + lib.concatStrings (map installTool tools) + ''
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
