{
  lib,
  pkgs,
  fetchFromGitHub,
  powershell,
  writeShellApplication,
}:

writeShellApplication {
  name = "adtimeline";
  runtimeInputs = [ powershell ];

  text = ''
    ADTIMELINE_PS1="${fetchFromGitHub {
      owner = "ANSSI-FR";
      repo = "ADTimeline";
      rev = "fa570aa15a03614b8dd1ea956abb556f47f4f453";
      hash = "sha256-nTYt1A5Bflfeya+Su0cHzv6e7G6+ZRXAtUR63uVljL8=";
    }}/ADTimeline.ps1"
    exec pwsh -NoProfile -File "$ADTIMELINE_PS1" "$@"
  '';

  meta = {
    description = "Timeline of Active Directory changes with replication metadata (ANSSI-FR)";
    license = lib.licenses.gpl3;
    mainProgram = "adtimeline";
  };
}
