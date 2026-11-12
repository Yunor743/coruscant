{
  lib,
  writeShellApplication,
  nodejs,
}:

writeShellApplication {
  name = "rea";
  runtimeInputs = [ nodejs ];

  text = ''
    exec npx -y rea-agents@6.9.0 "$@"
  '';

  meta = {
    description = "rea: reverse engineer anything with agents, from app behavior down to native binaries (on-demand via npx rea-agents)";
    license = lib.licenses.mit;
    mainProgram = "rea";
  };
}
