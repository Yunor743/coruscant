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
      runtimeInputs = [ (inputs.omo-flake.packages.${system}.omo) pkgs.curl pkgs.jq pkgs.poppler-utils pkgs.systemd pkgs.typst ];
      text = ''
        # Autonomous analyst entrypoint: run the omo standalone orchestrator
        # (print mode, telemetry off) over the case in /shared.
        export OMO_DISABLE_TELEMETRY=1
        export DO_NOT_TRACK=1
        # omo kills an eval cell after its run budget (default 300 s, the
        # agent picked 900 s on collect_2) and the kill aborts the whole
        # session; chainsaw/hayabusa/plaso over a real collection run longer.
        # Raise the default the agent sees, and tell it below to run long
        # tools through bash in the background.
        export SENPI_CODEMODE_RUN_BUDGET_SECONDS=14400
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
        # requested model, else "coruscant-default" (the stable name served by
        # `nix run .#gateway`), else the first id of /v1/models (plain model
        # server without gateway); all ids are declared so they can be
        # switched by hand.
        if [ "$user_omo_config" -eq 0 ]; then
          # Host port behind the relay (runner's --host-port), for messages only.
          host_port="$(cat /run/coruscant/host-port 2>/dev/null || echo 11434)"
          models="$(curl -sf --max-time 5 "''${auth[@]}" http://127.0.0.1:11434/v1/models | jq -c '[.data[]?.id]' 2>/dev/null || echo '[]')"
          if [ "$(jq 'length' <<<"$models")" -eq 0 ]; then
            status="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "''${auth[@]}" http://127.0.0.1:11434/v1/models || true)"
            if [ "$status" = 401 ] || [ "$status" = 403 ]; then
              echo "dfir-autonomous: the server on host:$host_port rejected the API key (HTTP $status): pass --api-key=KEY or CORUSCANT_API_KEY" >&2
              exit 1
            fi
            echo "dfir-autonomous: no model served on host:$host_port (start ollama / your model server on the host, or provide ~/.coruscant/omo/)" >&2
            exit 1
          fi
          if [ -n "$requested" ]; then
            if ! jq -e --arg m "$requested" 'index($m) != null' <<<"$models" >/dev/null; then
              echo "dfir-autonomous: model '$requested' is not served on host:$host_port (served: $(jq -r 'join(", ")' <<<"$models"))" >&2
              exit 1
            fi
            picked="$requested"
          else
            picked="$(jq -r 'if index("coruscant-default") != null then "coruscant-default" else .[0] end' <<<"$models")"
          fi
          # omo agents need tool calls. Ollama reports per-model capabilities
          # on /api/show (other OpenAI-compatible servers don't: no check).
          caps="$(curl -sf --max-time 5 "''${auth[@]}" http://127.0.0.1:11434/api/show -d "$(jq -nc --arg m "$picked" '{model: $m}')" | jq -c '.capabilities // empty' 2>/dev/null || true)"
          if [ -n "$caps" ] && ! jq -e 'index("tools")' <<<"$caps" >/dev/null; then
            echo "dfir-autonomous: warning: '$picked' does not advertise tool calls, pass --model=<name> to choose another" >&2
          fi
          model="local/$picked"
          sampling='{}'
          # Strata otherwise enables thinking even for a non-reasoning model
          # declaration. A thinking-only summary has content:null and omo aborts.
          health="$(curl -sf --max-time 5 "''${auth[@]}" http://127.0.0.1:11434/health || true)"
          if jq -e '.service == "strata"' <<<"$health" >/dev/null 2>&1; then
            sampling='{"reasoning_effort":"none","chat_template_kwargs":{"enable_thinking":false}}'
          fi
          mkdir -p /root/.omo/agent
          rm -f /root/.omo/agent/models.json /root/.omo/agent/settings.json /root/.omo/omo.jsonc
          jq -n --argjson ids "$models" --argjson sampling "$sampling" --arg key "''${api_key:-local}" '{providers: {local: {
            name: "Host model server (11434)",
            baseUrl: "http://127.0.0.1:11435/v1",
            api: "openai-completions",
            # omo only lists models whose provider has credentials: the given
            # key, else a placeholder (local servers ignore it).
            apiKey: $key,
            # Bound working context rather than trusting the server maximum:
            # collect_2 repeated successful calls around 48-56k tokens.
            models: [$ids[] | {id: ., name: ., contextWindow: 49152,
              maxTokens: 8192, samplingParams: $sampling}]
          }}}' > /root/.omo/agent/models.json
          # Local servers are slow on big contexts: omo's 5-minute request /
          # stream-start / idle timeouts abort the turn ("The operation was
          # aborted") before the first token once the session reaches ~50k
          # tokens, and the adaptive compaction budget (~3 min) rejects the
          # summary, so the context never shrinks. Raise them all to omo's
          # 30-minute ceiling. Same for the 30 s liveness cap of the retry
          # that follows a stream timeout (the retry re-sends the whole
          # prompt), and drop the 15-min keep-alive-only cap (the 30-min
          # start/idle bounds already limit a request).
          jq -n --arg m "$model" '{
            defaultModel: $m,
            # Local models can use the native shell/file tools without writing
            # a JavaScript wrapper for every command. This avoids repeated
            # malformed eval cells and restores direct bash/write calls.
            disabledBuiltinExtensions: ["codemode"],
            httpIdleTimeoutMs: 1800000,
            retry: {provider: {timeoutMs: 1800000, streamStartTimeoutMs: 1800000,
              streamRetryTimeoutMs: 1800000, keepAliveTimeoutMs: 0}},
            compaction: {reserveTokens: 8192, keepRecentTokens: 4096,
              summarizationMaxDurationMs: 1800000}
          }' > /root/.omo/agent/settings.json
          # Same agent/category/memory keys as the coruscant CLI's
          # omo.jsonc.example (crates/coruscant/src/main.rs).
          jq -n --arg m "$model" '{
            model_profile: $m,
            task: {default_concurrency: 1, global_concurrency: 1,
              provider_concurrency: {local: 1}, team: {max_parallel_members: 1}},
            agents: (["explore", "librarian", "plan-consultant", "plan-reviewer", "omo-native-code-reviewer"]
              | map({key: ., value: {model: $m}}) | from_entries),
            categories: (["architect", "visual-engineering", "ultrabrain", "deep-low", "deep-high", "artistry",
                "quick", "unspecified-low", "unspecified-high", "writing"]
              | map({key: ., value: {model: $m}}) | from_entries),
            # Case notes on /shared are the durable investigation memory.
            # Background reflection/facts/dream requests contend with the
            # analyst on a single local inference slot.
            memory: {enabled: false, reflection: {category: "architect"}, facts: {model: $m}}
          }' > /root/.omo/omo.jsonc
          echo "dfir-autonomous: all omo agents -> $model @ host:$host_port" >&2
        fi
        # Keep omo's logs with the case, whatever the outcome, so an aborted
        # run can be diagnosed from the host.
        logs_dir="/shared/analysis/omo-logs/$(date -u +%Y%m%dT%H%M%SZ)"
        # shellcheck disable=SC2329 # invoked by the EXIT trap
        save_logs() {
          mkdir -p "$logs_dir" && cp -r /root/.omo/agent/logs/. "$logs_dir/" 2>/dev/null || true
          cp -r /root/.omo/agent/sessions "$logs_dir/" 2>/dev/null || true
        }
        trap save_logs EXIT
        # A single failed request makes omo abandon the whole session ("The
        # operation was aborted."). Resume instead of losing the run: up to
        # CORUSCANT_MAX_RESUMES (default 3) new omo sessions continue from
        # /shared/analysis until the report exists.
        max_resumes="''${CORUSCANT_MAX_RESUMES:-3}"
        if ! [[ "$max_resumes" =~ ^[0-9]{1,3}$ ]]; then
          echo "dfir-autonomous: CORUSCANT_MAX_RESUMES must be an integer from 0 to 999" >&2
          exit 2
        fi
        max_resumes=$((10#$max_resumes))
        started_marker="$(mktemp)"
        report_done() {
          [ -s /shared/report/report.pdf ] && [ /shared/report/report.pdf -nt "$started_marker" ] &&
            pdfinfo /shared/report/report.pdf 2>/dev/null | awk '/^Pages:/ { valid = ($2 > 0) } END { exit !valid }'
        }
        run_with_resume() {
          local mission="$1" resume_mission="$2" require_report="''${3:-0}" rc=0 attempt=0
          # A local sequential analyst only needs filesystem and shell tools.
          # Unused orchestration schemas consumed 18k tokens before any evidence.
          local tool_args=()
          if [ "''${user_omo_config:-1}" -eq 0 ]; then
            tool_args=(--tools "read,bash,edit,write,grep,find,ls")
          fi
          while true; do
            rc=0
            # Supervise the complete process tree, including detached omo workers.
            # Custom missions need not produce case checkpoints.
            local progress_timeout="''${CORUSCANT_PROGRESS_TIMEOUT:-5400}"
            if [ "$require_report" -eq 0 ]; then progress_timeout="''${CORUSCANT_PROGRESS_TIMEOUT:-0}"; fi
            CORUSCANT_PROGRESS_TIMEOUT="$progress_timeout" ${pkgs.python3}/bin/python3 ${./supervise.py} omo "''${tool_args[@]}" -p "$mission" -e ${./bounded-output.mjs} || rc=$?
            save_logs
            # An operator stop is not a request to restart the investigation.
            if [ "$rc" -eq 130 ] || [ "$rc" -eq 143 ]; then return "$rc"; fi
            if [ "$require_report" -eq 1 ]; then
              if [ "$rc" -eq 0 ] && report_done; then return 0; fi
              if [ "$rc" -eq 0 ]; then rc=1; fi
            elif [ "$rc" -eq 0 ]; then
              return 0
            fi
            if [ "$attempt" -ge "$max_resumes" ]; then
              echo "dfir-autonomous: mission incomplete after $attempt resumes (rc=$rc)" >&2
              if [ "$require_report" -eq 1 ] && [ "''${user_omo_config:-1}" -eq 0 ]; then
                # Preserve a usable, explicitly partial deliverable without
                # disguising an unsuccessful investigation as exit 0.
                ${pkgs.python3}/bin/python3 ${./report-snapshot.py} ||
                  echo "dfir-autonomous: partial report generation also failed; see saved logs" >&2
              fi
              return "$rc"
            fi
            attempt=$((attempt + 1))
            echo "dfir-autonomous: mission incomplete (rc=$rc), resuming ($attempt/$max_resumes)" >&2
            mission="$resume_mission"
            if [ "$require_report" -eq 1 ] || [ "$rc" -eq 75 ]; then
              mission="$mission The last attempt failed to finish. Work sequentially; do not delegate more tasks. FIRST read CASE.md and the report template, then WRITE AND COMPILE report/report.typ to report/report.pdf within your next ten tool calls. Use existing evidence and state uncertainties and missing checks explicitly. Do not read archived transcripts or start any new parser before this draft exists. Then perform targeted checks and update the draft. Document unresolved questions and analysis coverage honestly; never claim an unperformed verification. Do not repeat a failed command more than twice without changing the approach."
            fi
          done
        }
        long_tools_rule="Long-running tools (chainsaw/hayabusa/sigma hunts over a whole winevt/Logs, plaso, MFTECmd on a full \$MFT, bulk EZ Tools runs) can take more than 15 minutes: launch them in the background with the available shell tool (nohup ... > /shared/analysis/<tool>/run.log 2>&1 &) and poll for completion. Generated local settings expose bash and file tools directly; use those tools without a JavaScript wrapper. If a custom configuration exposes only eval, call tool.bash inside a short eval cell and poll in separate cells. Save each finding with evidence references as it is verified, keep CASE.md current, and collect delegated results before finishing the report."
        resume_context="A previous autonomous session on this case was interrupted. Its outputs are in /shared/analysis (read /shared/analysis/CASE.md, /shared/analysis/findings/ and /shared/analysis/command-log.md first if they exist). Prior transcripts are archived under analysis/omo-logs/*/sessions; use targeted searches if a conclusion was not saved elsewhere, never load entire transcripts. Reuse complete, valid tool outputs; rerun only incomplete or invalid outputs. Continue the work from where it stopped."
        if [ "$#" -gt 0 ]; then
          run_with_resume "$* $long_tools_rule" "$resume_context Continue the previous mission: $* $long_tools_rule"
          exit $?
        fi
        # No mission given: run the default end-to-end DFIR investigation
        # (aligned with the dfir-workflow / findings-verification / dfir-report
        # skills installed for the agent).
        echo "dfir-autonomous: no mission given, using the default DFIR investigation mission" >&2
        report_steps="cross-validate every finding (findings-verification skill), then produce the final investigation report following the dfir-report skill: copy /etc/dfir/report-template.typ to /shared/report/report.typ, fill it from the verified findings, compile it with typst into /shared/report/report.pdf and verify the PDF has a page count above zero."
        run_with_resume "Perform a complete autonomous DFIR investigation of the case artifacts placed in /shared (discover the source artifacts first; existing outputs in /shared/analysis and /shared/report are prior work, not source evidence. Inspect prior outputs and command logs, resume completed work, and rerun a tool only if its output is incomplete or invalid). If prior analyses already exist, FIRST write a findings register and report draft from the verified observations, clearly marking unresolved checks, then complete those checks and refine the draft. Do not spend the whole session reading without persisting conclusions. Follow the dfir-workflow skill end to end: triage, acquisition, per-domain analysis with the installed DFIR toolset, timeline correlation, and systematic cross-validation of every finding (findings-verification skill: no single-tool claims, benign alternatives ruled out). Write all intermediate outputs under /shared/analysis/ (one directory per tool) and log every command with its exact invocation in /shared/analysis/command-log.md so the report is reproducible. Finish by producing the final investigation report: copy /etc/dfir/report-template.typ to /shared/report/report.typ, fill it from the verified findings, and compile it with typst into /shared/report/report.pdf (verify the PDF has a page count above zero). $long_tools_rule" \
          "$resume_context Finish the per-domain analysis still missing, then $report_steps $long_tools_rule" 1
        exit $?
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
