{
  lib,
  python3Packages,
  fetchFromGitHub,
}:

python3Packages.buildPythonApplication rec {
  pname = "analyzemft";
  version = "3.1.1";

  src = fetchFromGitHub {
    owner = "rowingdude";
    repo = "analyzeMFT";
    rev = "v3.1.1.0";
    hash = "sha256-piCH88uQaRt3U1g+hfkBL1wVrN5C9v1sXVaAV6YQioo=";
  };

  pyproject = true;
  build-system = with python3Packages; [ setuptools ];

  dependencies = with python3Packages; [
    pyyaml
    openpyxl
  ];

  meta = {
    description = "Parse the $MFT from an NTFS filesystem and present results in multiple formats";
    license = lib.licenses.mit;
    mainProgram = "analyzemft";
  };
}
