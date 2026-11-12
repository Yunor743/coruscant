{
  lib,
  pkgs,
  python3Packages,
  fetchFromGitHub,
  fetchPypi,
  writeShellApplication,
}:

let
  # nixpkgs ships pyroaring 1.0.4; Zircolite 4.5.0 needs >= 1.1.0.
  pyroaring-newer = python3Packages.buildPythonPackage rec {
    pname = "pyroaring";
    version = "1.2.0";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-4zv4/I2KrXNz9iFHy12/rw/c8Zr4Bp0DTNjvT7QaeK8=";
    };

    build-system = with python3Packages; [ setuptools cython ];

    doCheck = false;

    meta = {
      description = "Efficient and scalable roaring bitmap library";
      license = lib.licenses.mit;
    };
  };

  pysigma-backend-sqlite2 = python3Packages.buildPythonPackage rec {
    pname = "pysigma-backend-sqlite";
    version = "2.1.1";
    pyproject = true;

    src = fetchPypi {
      pname = "pysigma_backend_sqlite";
      inherit version;
      hash = "sha256-31AOBKFYm4YEQ2vbAQbUuJp6sxFZtZeJvpQ1/dJVo18=";
    };

    build-system = with python3Packages; [ setuptools poetry-core ];

    dependencies = [ python3Packages.pysigma ];

    pythonRelaxDeps = [ "pysigma" ];

    meta = {
      description = "SQLite backend for pySigma (2.x series, pairs with pysigma 1.5.x)";
      license = lib.licenses.lgpl21;
    };
  };

  restrictedpython = python3Packages.buildPythonPackage rec {
    pname = "RestrictedPython";
    version = "9.0";
    pyproject = true;

    pypaBuildFlags = [ "--skip-dependency-check" ];

    src = fetchPypi {
      pname = "restrictedpython";
      inherit version;
      hash = "sha256-noCcwHO5OY9BCE8bgBz5qMKhJv6wADtq9S/t6yo0COE=";
    };

    build-system = with python3Packages; [
      setuptools
      wheel
    ];

    pythonRelaxDeps = [ "setuptools" ];

    meta = {
      description = "Restricted execution environment for untrusted Python code";
      license = lib.licenses.zpl21;
    };
  };

  pyenv = python3Packages.python.withPackages (
    ps: with ps; [
      orjson
      rich
      rich-argparse
      chardet
      restrictedpython
      requests
      jinja2
      evtx
      lxml
      pysigma
      pysigma-backend-sqlite2
      pysigma-pipeline-sysmon
      pysigma-pipeline-windows
      pyyaml
      psutil
      urllib3
      py7zr
      ijson
      pyahocorasick
      pyroaring-newer
      regex
      duckdb
    ]
  );

  zircolite = python3Packages.buildPythonPackage rec {
    pname = "Zircolite";
    version = "4.5.0";
    pyproject = true;

    src = fetchFromGitHub {
      owner = "wagga40";
      repo = "Zircolite";
      rev = "v4.5.0";
      hash = "sha256-34ESerJ86XFvQKc02bXVFZx078v2Ad+KDMR9X+T5jyw=";
    };

    build-system = with python3Packages; [
      setuptools
      cython
    ];

    dependencies = with python3Packages; [
      orjson
      rich
      rich-argparse
      chardet
      requests
      jinja2
      evtx
      lxml
      pysigma
      pyyaml
      psutil
      urllib3
      py7zr
      ijson
      pyahocorasick
      pyroaring-newer
      regex
      duckdb
    ] ++ [
      pysigma-backend-sqlite2
      pysigma-pipeline-sysmon
      pysigma-pipeline-windows
      restrictedpython
    ];

    pythonRelaxDeps = [
      "chardet"
      "pysigma"
      "duckdb"
    ];

    doCheck = false;

    meta = {
      description = "Standalone SIGMA-based detection tool for EVTX, Auditd and Sysmon for Linux logs";
      license = lib.licenses.lgpl3Plus;
    };
  };
in
writeShellApplication {
  name = "zircolite";
  runtimeInputs = [ pyenv ];

  text = ''
    export PYTHONPATH="${zircolite}/${python3Packages.python.sitePackages}''${PYTHONPATH:+:$PYTHONPATH}"
    exec ${pyenv}/bin/python -m zircolite "$@"
  '';

  passthru.pythonPackage = zircolite;

  meta = {
    description = "Standalone SIGMA-based detection tool for EVTX, Auditd and Sysmon for Linux logs";
    license = lib.licenses.lgpl3Plus;
    mainProgram = "zircolite";
  };
}
