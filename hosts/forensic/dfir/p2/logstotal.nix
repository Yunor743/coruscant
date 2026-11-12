{
  lib,
  fetchFromGitHub,
  writeShellApplication,
  go-task,
  bash,
  coreutils,
}:

let
  src = fetchFromGitHub {
    owner = "wagga40";
    repo = "LogsTotal";
    rev = "v1.2.2";
    hash = "sha256-sQQhV8NAtYQLpRbQSkDF0oymIC8HAL6GAqK+6soI3v0=";
  };
in
writeShellApplication {
  name = "logstotal";
  runtimeInputs = [ go-task bash coreutils ];

  text = ''
    LOGSTOTAL_SRC="${src}"
    exec bash "$LOGSTOTAL_SRC/logstotal" "$@"
  '';

  meta = {
    description = "LogsTotal command runner: self-hosted multi-engine sigma detection for event logs (service managed via its Taskfile)";
    license = lib.licenses.mit;
    mainProgram = "logstotal";
  };
}
