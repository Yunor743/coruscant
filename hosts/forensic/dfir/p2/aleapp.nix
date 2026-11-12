{
  lib,
  pkgs,
  fetchFromGitHub,
  python3,
  python3Packages,
}:

let
  pyenv = python3.withPackages (
    ps: with ps; [
      tkinter
      pycryptodome
      protobuf
      pillow
      pytz
      simplekml
    ]
  );
in
pkgs.stdenv.mkDerivation {
  pname = "aleapp";
  version = "2026.4.5";

  src = fetchFromGitHub {
    owner = "abrignoni";
    repo = "ALEAPP";
    rev = "v2026.4.5";
    hash = "sha256-KlxENMho7b1tJNrDfjoZS8gLbtjSIrmX6NCvuPhhhQw=";
  };

  nativeBuildInputs = [ pkgs.makeWrapper ];

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/aleapp $out/bin
    cp -r . $out/share/aleapp/
    makeWrapper ${pyenv}/bin/python $out/bin/aleapp \
      --add-flags "$out/share/aleapp/aleapp.py"
    runHook postInstall
  '';

  meta = {
    description = "Android Logs, Events, And Protobuf Parser";
    license = lib.licenses.mit;
    mainProgram = "aleapp";
  };
}
