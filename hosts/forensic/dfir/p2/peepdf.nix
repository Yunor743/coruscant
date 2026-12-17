{
  lib,
  fetchPypi,
  python3Packages,
}:

let
  pythonaes = python3Packages.buildPythonPackage rec {
    pname = "pythonaes";
    version = "1.0";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-cd0xwDUAuMugb4PxdgPcyh3RwTCPva73UvNT7Rqvn2c=";
    };

    build-system = [ python3Packages.setuptools ];

    meta = {
      description = "Pure-python AES implementation used by peepdf";
      license = lib.licenses.mit;
    };
  };

  # python3.12 is not the nixpkgs default interpreter, so these two are not in
  # the binary cache and get built on the user's machine: skip their test
  # suites so a flaky test can never break `nix run`.
  jsbeautifier = (python3Packages.jsbeautifier.override {
    editorconfig = python3Packages.editorconfig.overridePythonAttrs (_: { doCheck = false; });
  }).overridePythonAttrs (_: { doCheck = false; });
in
python3Packages.buildPythonApplication rec {
  pname = "peepdf";
  version = "0.4.2";
  pyproject = true;

  src = fetchPypi {
    inherit pname version;
    hash = "sha256-fYZtAuzSIlwK9DODLvA0uq7YGf23X1nxOAdup1vadOk=";
  };

  build-system = [ python3Packages.setuptools ];

  dependencies = [
    pythonaes
    jsbeautifier
  ] ++ (with python3Packages; [
    future
    colorama
    pillow
  ]);

  pythonRelaxDeps = [
    "jsbeautifier"
    "colorama"
    "Pillow"
  ];

  meta = {
    description = "Powerful Python tool to analyze PDF documents";
    license = lib.licenses.gpl3;
    mainProgram = "peepdf";
  };
}
