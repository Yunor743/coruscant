{
  lib,
  pkgs,
  fetchFromGitHub,
  fetchPypi,
  python3,
  python3Packages,
}:

let
  bencoding = python3Packages.buildPythonPackage rec {
    pname = "bencoding";
    version = "0.2.6";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-Q8zjHUhj4p1rxhFVHU6fJlK+KZXp1eFbRtg4PxgNREA=";
    };

    build-system = with python3Packages; [ setuptools ];

    meta = {
      description = "Bencode encoder/decoder for bittorrent metadata";
      license = lib.licenses.bsd3;
    };
  };

  pyenv = python3.withPackages (
    ps: with ps; [
      tkinter
      beautifulsoup4
      bencoding
      ijson
      mammoth
      msgpack
      openpyxl
      pillow-heif
      pillow
      pycryptodome
      pypdf
      pdfminer-six
      pytz
      simplekml
      xmltodict
      xlrd
    ]
  );
in
pkgs.stdenv.mkDerivation {
  pname = "rleapp";
  version = "2026.4.5";

  src = fetchFromGitHub {
    owner = "abrignoni";
    repo = "RLEAPP";
    rev = "v2026.4.5";
    hash = "sha256-bwCxhmgZOoIfICnFcBWBL0I77oJS/qEJNeeZtFYrODU=";
  };

  nativeBuildInputs = [ pkgs.makeWrapper ];

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/rleapp $out/bin
    cp -r . $out/share/rleapp/
    makeWrapper ${pyenv}/bin/python $out/bin/rleapp \
      --add-flags "$out/share/rleapp/rleapp.py"
    runHook postInstall
  '';

  meta = {
    description = "Returns Logs Events And Properties Parser (generic LEAPP for many formats)";
    license = lib.licenses.mit;
    mainProgram = "rleapp";
  };
}
