{
  pkgs,
  inputs,
  system,
  ...
}: {
  home.stateVersion = "26.05";

  home.packages = with pkgs; [
    opencode
    neovim
  ] ++ [
    inputs.llm-agents.packages.${system}.oh-my-opencode
    # omo standalone: the default harness for AUTONOMOUS forensic analysis
    # (dfir-autonomous below). opencode stays the interactive/collaborative
    # harness behind herdr.
    inputs.omo-flake.packages.${system}.omo
    (pkgs.writeShellApplication {
      name = "dfir-autonomous";
      runtimeInputs = [ (inputs.omo-flake.packages.${system}.omo) pkgs.curl pkgs.jq ];
      text = ''
        # Autonomous analyst entrypoint: run the omo standalone orchestrator
        # (print mode, telemetry off) over the case in /shared.
        export OMO_DISABLE_TELEMETRY=1
        export DO_NOT_TRACK=1
        cd /shared
        # Model requested for this run: `nix run ... -- --model=NAME` (the
        # runner writes /run/coruscant/model), or CORUSCANT_MODEL by hand.
        requested="''${CORUSCANT_MODEL:-}"
        if [ -z "$requested" ] && [ -s /run/coruscant/model ]; then
          requested="$(cat /run/coruscant/model)"
        fi
        # API key for that server: `--api-key=KEY` / CORUSCANT_API_KEY on the
        # host (runner -> /run/coruscant/api-key), or CORUSCANT_API_KEY here.
        api_key="''${CORUSCANT_API_KEY:-}"
        if [ -z "$api_key" ] && [ -s /run/coruscant/api-key ]; then
          api_key="$(cat /run/coruscant/api-key)"
        fi
        auth=()
        [ -n "$api_key" ] && auth=(-H "Authorization: Bearer $api_key")
        # Otherwise a user omo config (linked from ~/.coruscant/omo by
        # harness-config-link) wins; detect it BEFORE omo setup, which may
        # write its own files into ~/.omo.
        user_omo_config=0
        if [ -z "$requested" ] && { [ -e /root/.omo/omo.jsonc ] || [ -e /root/.omo/agent/models.json ]; }; then
          user_omo_config=1
        fi
        # Sync omo from the opencode config when only opencode/{auth.json,
        # opencode.jsonc} is provided: omo setup imports providers, API keys
        # and skills from the OpenCode setup into omo's agent config.
        omo setup --yes >/dev/null 2>&1 || true
        # Without a user config, point EVERY omo agent at the host's model
        # server (localhost:11434, relayed by host-port-forward-11434): the
        # requested model, else the first id of /v1/models; all ids are
        # declared so they can be switched by hand.
        if [ "$user_omo_config" -eq 0 ]; then
          models="$(curl -sf --max-time 5 "''${auth[@]}" http://127.0.0.1:11434/v1/models | jq -c '[.data[]?.id]' 2>/dev/null || echo '[]')"
          if [ "$(jq 'length' <<<"$models")" -eq 0 ]; then
            status="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "''${auth[@]}" http://127.0.0.1:11434/v1/models || true)"
            if [ "$status" = 401 ] || [ "$status" = 403 ]; then
              echo "dfir-autonomous: the server on host:11434 rejected the API key (HTTP $status): pass --api-key=KEY or CORUSCANT_API_KEY" >&2
              exit 1
            fi
            echo "dfir-autonomous: no model served on host:11434 (start ollama / your model server on the host, or provide ~/.coruscant/omo/)" >&2
            exit 1
          fi
          if [ -n "$requested" ]; then
            if ! jq -e --arg m "$requested" 'index($m) != null' <<<"$models" >/dev/null; then
              echo "dfir-autonomous: model '$requested' is not served on host:11434 (served: $(jq -r 'join(", ")' <<<"$models"))" >&2
              exit 1
            fi
            picked="$requested"
          else
            picked="$(jq -r '.[0]' <<<"$models")"
          fi
          # omo agents need tool calls. Ollama reports per-model capabilities
          # on /api/show (other OpenAI-compatible servers don't: no check).
          caps="$(curl -sf --max-time 5 "''${auth[@]}" http://127.0.0.1:11434/api/show -d "$(jq -nc --arg m "$picked" '{model: $m}')" | jq -c '.capabilities // empty' 2>/dev/null || true)"
          if [ -n "$caps" ] && ! jq -e 'index("tools")' <<<"$caps" >/dev/null; then
            echo "dfir-autonomous: warning: '$picked' does not advertise tool calls, pass --model=<name> to choose another" >&2
          fi
          model="local/$picked"
          mkdir -p /root/.omo/agent
          rm -f /root/.omo/agent/models.json /root/.omo/agent/settings.json /root/.omo/omo.jsonc
          jq -n --argjson ids "$models" --arg key "''${api_key:-local}" '{providers: {local: {
            name: "Host model server (11434)",
            baseUrl: "http://127.0.0.1:11434/v1",
            api: "openai-completions",
            # omo only lists models whose provider has credentials: the given
            # key, else a placeholder (local servers ignore it).
            apiKey: $key,
            models: [$ids[] | {id: ., name: .}]
          }}}' > /root/.omo/agent/models.json
          # Local servers are slow on big contexts: omo's 5-minute request /
          # stream-start / idle timeouts abort the turn ("The operation was
          # aborted") before the first token once the session reaches ~50k
          # tokens, and the adaptive compaction budget (~3 min) rejects the
          # summary, so the context never shrinks. Raise them all to omo's
          # 30-minute ceiling.
          jq -n --arg m "$model" '{
            defaultModel: $m,
            httpIdleTimeoutMs: 1800000,
            retry: {provider: {timeoutMs: 1800000, streamStartTimeoutMs: 1800000}},
            compaction: {summarizationMaxDurationMs: 1800000}
          }' > /root/.omo/agent/settings.json
          # Same agent/category/memory keys as the coruscant CLI's
          # omo.jsonc.example (crates/coruscant/src/main.rs).
          jq -n --arg m "$model" '{
            model_profile: $m,
            agents: (["explore", "librarian", "plan-consultant", "plan-reviewer", "omo-native-code-reviewer"]
              | map({key: ., value: {model: $m}}) | from_entries),
            categories: (["architect", "visual-engineering", "ultrabrain", "deep-low", "deep-high", "artistry",
                "quick", "unspecified-low", "unspecified-high", "writing"]
              | map({key: ., value: {model: $m}}) | from_entries),
            memory: {reflection: {category: "architect"}, facts: {model: $m}}
          }' > /root/.omo/omo.jsonc
          echo "dfir-autonomous: all omo agents -> $model @ host:11434" >&2
        fi
        if [ "$#" -gt 0 ]; then
          exec omo -p "$@"
        fi
        # No mission given: run the default end-to-end DFIR investigation
        # (aligned with the dfir-workflow / findings-verification / dfir-report
        # skills installed for the agent).
        # Sync omo from the opencode config when only opencode/{auth.json,
        # opencode.jsonc} is provided: omo setup imports providers, API keys
        # and skills from the OpenCode setup into omo's agent config.
        echo "dfir-autonomous: no mission given, using the default DFIR investigation mission" >&2
        exec omo -p "Perform a complete autonomous DFIR investigation of the case artifacts placed in /shared (discover them first; ignore /shared/analysis and /shared/report). Follow the dfir-workflow skill end to end: triage, acquisition, per-domain analysis with the installed DFIR toolset, timeline correlation, and systematic cross-validation of every finding (findings-verification skill: no single-tool claims, benign alternatives ruled out). Write all intermediate outputs under /shared/analysis/ (one directory per tool) and log every command with its exact invocation in /shared/analysis/command-log.md so the report is reproducible. Finish by producing the final investigation report: copy /etc/dfir/report-template.typ to /shared/report/report.typ, fill it from the verified findings, and compile it with typst into /shared/report/report.pdf (verify the PDF has a page count above zero)."
      '';
      meta = {
        description = "Run the autonomous forensic analyst (omo standalone orchestrator) on the case in /shared";
        mainProgram = "dfir-autonomous";
      };
    })
  ];

  home.file = {
    ".config/opencode" = {
      source = dotfiles/opencode;
      recursive = true;
    };
    ".bash_profile".source = dotfiles/bash_profile;
    # DFIR command history (exegol history.d style): example commands per
    # tool, seeded into the interactive shell history on first login.
    ".config/dfir-history.d" = {
      source = ./dotfiles/history.d;
      recursive = true;
    };
  };

  home.sessionVariables = {
    EDITOR = "nvim";
  };

  # zsh as the login shell (exegol-style workflow)
  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    history = {
      size = 1000000;
      save = 1000000;
      ignoreDups = true;
      share = true;
      extended = true;
    };
    initContent = ''
      # Start in the case directory
      [[ -d /shared ]] && cd /shared

      # DFIR example commands (exegol history.d style) loaded into the
      # IN-MEMORY history with fc -R. Two zsh traps shape this code:
      # - zsh reads HISTFILE only AFTER the rc has run, so fc -R calls made
      #   directly in the rc are wiped by that later read. Defer the seed to
      #   the first prompt via a precmd hook, which runs after the read.
      # - never write HISTFILE from the rc either: the same read/save cycle
      #   turns appended seeds into duplicates or truncates them.
      # fc -R entries persist naturally when a command is actually run, and
      # the awk pass (one process, exact-line hash) keeps repeated sessions
      # from re-seeding what the history file already holds.
      autoload -Uz add-zsh-hook
      _dfir_seeded=0
      _dfir_seed_history() {
        (( _dfir_seeded )) && return
        _dfir_seeded=1
        [ -d "$HOME/.config/dfir-history.d" ] || return
        local _fc_hist _dfir_seed
        _fc_hist=$(mktemp)
        _dfir_seed=$(mktemp)
        fc -ln 1 > "$_fc_hist" 2>/dev/null
        cat "$HOME"/.config/dfir-history.d/*(N) 2>/dev/null \
          | grep -v '^#' \
          | awk 'NR==FNR { h[$0]=1; next } length($0) && !($0 in h)' "$_fc_hist" - > "$_dfir_seed"
        [ -s "$_dfir_seed" ] && fc -R "$_dfir_seed"
        command rm -f "$_fc_hist" "$_dfir_seed"
      }
      add-zsh-hook precmd _dfir_seed_history

      # Launch the herdr multiplexer on interactive LOGIN shells only (SSH
      # login), mirroring bash_profile semantics. .zshrc also runs for every
      # nested interactive shell (herdr panes, subshells, agent shells), so a
      # bare -t 0 guard would nest herdr inside its own panes.
      if [[ -o login && -t 0 ]]; then
        SETUP_FILE="/tmp/stage-setup-done"
        if [[ ! -f "$SETUP_FILE" ]]; then
          herdr integration install opencode
          npx -y skills add ogulcancelik/herdr --skill herdr -y -g
          npx -y omo-herdr-dag@latest install >/dev/null 2>&1 ||
            echo "[setup] warning: omo-herdr-dag install failed (offline?)"
          touch "$SETUP_FILE"
        fi
        herdr
      fi
    '';
  };

  # fzf History Search: Ctrl-R over the seeded DFIR history
  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };
}
