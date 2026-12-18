# opencode for root, used by every host (home-manager module).
#
# Installs `opencode` behind a thin launcher, plus `oc` as a short name for
# it. Both are real executables rather than shell aliases, so they also work
# in one-shot runs (`nix run .#research -- oc run "..."`, a non-interactive
# shell where aliases are not expanded) and when herdr spawns opencode.
#
# The baked opencode.jsonc already targets the host's model entry point
# (provider `coruscant` = localhost:11434, model `coruscant-default`); the
# runner's --host-port is transparent here, since it only changes the host
# side of that relay. The launcher adds what is only known at run time:
#   - --model=NAME  (runner -> /run/coruscant/model, or CORUSCANT_MODEL):
#     becomes opencode's model and small_model, declared on the provider;
#   - --api-key=KEY (runner -> /run/coruscant/api-key, or CORUSCANT_API_KEY):
#     becomes the provider's apiKey.
# They are passed as OPENCODE_CONFIG_CONTENT, which opencode merges over its
# config files. An OPENCODE_CONFIG_CONTENT set by the caller is left alone.
#
# opencode 2 keeps a background server that reads this once, when it starts.
# The runner writes /run/coruscant/* before anything is launched, so every
# invocation of a VM run sees the same values; only a CORUSCANT_MODEL exported
# by hand mid-session needs `opencode service restart`.
{
  pkgs,
  ...
}: let
  opencode = pkgs.writeShellApplication {
    name = "opencode";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      if [ -z "''${OPENCODE_CONFIG_CONTENT:-}" ]; then
        model="''${CORUSCANT_MODEL:-}"
        if [ -z "$model" ] && [ -s /run/coruscant/model ]; then
          model="$(cat /run/coruscant/model)"
        fi
        api_key="''${CORUSCANT_API_KEY:-}"
        if [ -z "$api_key" ] && [ -s /run/coruscant/api-key ]; then
          api_key="$(cat /run/coruscant/api-key)"
        fi
        if [ -n "$model" ] || [ -n "$api_key" ]; then
          OPENCODE_CONFIG_CONTENT="$(jq -nc --arg m "$model" --arg k "$api_key" '
            {provider: {coruscant: (
              {npm: "@ai-sdk/openai-compatible",
               name: "Coruscant gateway (host:11434)",
               options: ({baseURL: "http://localhost:11434/v1"}
                 + (if $k != "" then {apiKey: $k} else {} end))}
              + (if $m != "" then {models: {($m): {name: $m, tool_call: true}}} else {} end))}}
            + (if $m != "" then {model: ("coruscant/" + $m), small_model: ("coruscant/" + $m)} else {} end)')"
          export OPENCODE_CONFIG_CONTENT
        fi
      fi
      exec ${pkgs.opencode}/bin/opencode "$@"
    '';
  };
  oc = pkgs.runCommand "oc" { } ''
    mkdir -p $out/bin
    ln -s ${opencode}/bin/opencode $out/bin/oc
  '';
in {
  home.packages = [ opencode oc ];
}
