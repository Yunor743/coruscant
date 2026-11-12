{
  lib,
  pkgs,
  fetchFromGitHub,
  python313,
  makeWrapper,
}:

pkgs.stdenv.mkDerivation {
  pname = "pdfid";
  version = "unstable-2026-10-13";

  src = fetchFromGitHub {
    owner = "DidierStevens";
    repo = "DidierStevensSuite";
    rev = "7d625d0b05c4638b981a2a2cc9a8481d7b73e56d";
    hash = "sha256-qDzANrFbx9Ydb3SxH0q77IzZUf7dgC34HvR8bOe9L8k=";
  };

  nativeBuildInputs = [ makeWrapper ];

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/pdfid $out/bin
    install -m 0644 $src/pdfid.py $src/pdfid.ini $src/pdf-parser.py $out/share/pdfid/
    makeWrapper ${python313}/bin/python3.13 $out/bin/pdfid \
      --add-flags "$out/share/pdfid/pdfid.py"
    makeWrapper ${python313}/bin/python3.13 $out/bin/pdf-parser \
      --add-flags "$out/share/pdfid/pdf-parser.py"
    runHook postInstall
  '';

  meta = {
    description = "pdfid scans PDF files for objects, JavaScript and other suspicious keywords; pdf-parser parses PDF objects";
    license = lib.licenses.free;
    mainProgram = "pdfid";
  };
}
