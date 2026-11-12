{
  lib,
  pkgs,
  fetchFromGitHub,
  fetchPypi,
  python3Packages,
  python3,
}:

let
  pythonPackages = python3Packages;

  nska-deserialize = pythonPackages.buildPythonPackage rec {
    pname = "nska_deserialize";
    version = "1.5.1";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-qAQP3OGcVGc8CL/bqaO8nrHsUZsGuVdfInRAunjsCAk=";
    };

    build-system = with pythonPackages; [ setuptools ];

    dependencies = with pythonPackages; [
      biplist
      cryptography
    ];

    meta = {
      description = "Deserialize ITNS 5 format property lists used by iOS artifacts";
      license = lib.licenses.mit;
    };
  };

  pytypedstream = pythonPackages.buildPythonPackage rec {
    pname = "pytypedstream";
    version = "0.1.0";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-w7AXkOZnGJlm6Y/P62OMwFQTWOpzSHRWGf5Y4+jJ/VE=";
    };

    build-system = with pythonPackages; [ setuptools ];

    meta = {
      description = "Reader for Apple typedstream archives";
      license = lib.licenses.mit;
    };
  };

  pyenv = python3.withPackages (
    ps: with ps; [
      tkinter
      pycryptodome
      protobuf
      cryptography
      pillow
      pyasn1
      pytz
      simplekml
      nska-deserialize
      pytypedstream
    ]
  );
in
pkgs.stdenv.mkDerivation {
  pname = "ileapp";
  version = "2026.4.6";

  src = fetchFromGitHub {
    owner = "abrignoni";
    repo = "ILEAPP";
    rev = "v2026.4.6";
    hash = "sha256-FnegiEfturGfT27gbqwkmNmeAX5sJidp5Tm2s7c6Oew=";
  };

  nativeBuildInputs = [ pkgs.makeWrapper ];

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/ileapp $out/bin
    cp -r . $out/share/ileapp/
    makeWrapper ${pyenv}/bin/python $out/bin/ileapp \
      --add-flags "$out/share/ileapp/ileapp.py"
    runHook postInstall
  '';

  meta = {
    description = "iOS Logs, Events, And Plist Parser";
    license = lib.licenses.mit;
    mainProgram = "ileapp";
  };
}
