{
  lib,
  python3Packages,
  fetchFromGitHub,
}:

python3Packages.buildPythonApplication rec {
  pname = "peepdf";
  version = "0.4.2";
  pyproject = true;

  src = fetchFromGitHub {
    owner = "jesparza";
    repo = "peepdf";
    rev = "c74dc65c0ac7e506bae4f2582a2435ec50741f40";
    hash = "sha256-XBUKrec26eqs8TAaDSO++Pvi+byVpZ7StAXTU+rdJxc=";
  };

  build-system = with python3Packages; [ setuptools ];

  meta = {
    description = "Powerful Python tool to analyze PDF documents";
    license = lib.licenses.gpl3;
    mainProgram = "peepdf";
  };
}
