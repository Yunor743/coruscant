# AGENTS.md

Guidance for AI agents working on the Coruscant codebase: a Nix flake that boots
sandboxed MicroVMs for autonomous/cybersecurity agents (opencode + herdr), with
a "docker run"-style one-shot CLI.

## TL;DR

- NixOS flake (`flake.nix`) that builds one MicroVM (via `microvm.nix`) per host,
  each exposed as a `nix run` **app**.
- Three hosts: `research` (`run-research`, project dir read/write), `reverse`
  (`run-reverse`, project dir read-only) and `forensic` (`run-forensic`, project
  dir read/write) - the DFIR analyst VM with the full forensic toolset, an
  exegol-style `history.d` command history, autonomous-analyst opencode skills
  and a typst report workflow (inventory: `docs/DFIR-INTEGRATION.md`).
- `nix run .#<host> [--flags] -- cmd...` boots the VM, runs `cmd` inside it, then
  auto-shuts it down and propagates the exit code. Without a command → interactive SSH session.
- Everything instance-specific (SSH port, store overlay, QMP socket, 9p share,
  9p CPU/RAM) is injected **at runtime**; almost nothing is baked into the image.

## Invocation / CLI (the product contract)

```bash
# interactive session (type `exit` to stop the VM)
nix run .#research

# one-shot: run a command, stream output, auto-shutdown, propagate exit code
nix run .#research -- opencode run "cherche une vulnérabilité"
nix run .#research -- ls /shared

# resource overrides (consumed by the runner, not passed to the guest)
nix run .#research -- --cpu=2 --ram=2048 ls /shared   # RAM in MB
nix run .#reverse  -- --cpu=8 --ram=16g opencode run "…"   # or Ng
nix run --impure .#forensic -- --model=qwen3.8:27b dfir-autonomous   # model on host:11434
```

Defaults: **4 CPUs / 8192 MB RAM**. `--cpu` ∈ [1,64] integer; `--ram` ≥ 512 MB
(with optional `m`/`g` suffix). This guest needs **~4 GB RAM minimum** to boot
reliably (docker, herdr, nodejs, opencode + erofs store): below that you'll see
opencode OOM-killed (exit 137, "Killed") or the store mount failing into
emergency mode — expected, not a bug. The runner prints a warning when
`--ram < 4096`.

`--` is NOT printed in the docs but is required to separate flags/command from
`nix run`'s own args. The command forwarded to the guest runs in `/shared`
(the host CWD shared via 9p) with `PATH=/run/current-system/sw/bin:/root/.nix-profile/bin:...`.

## Architecture / how it works

### `flake.nix`

`mkHost name hostModule` (flake.nix:23):
1. Builds a NixOS system (`config`) with modules: `microvm`, `home-manager`,
   `r2mcp-nix`, and the host module.
2. `runner = config.config.microvm.runner.qemu` — microvm's QEMU launcher binary.
3. `run = pkgs.writeShellApplication { name; runtimeInputs; text }` — the actual
   CLI script (`bin/<name>`). This is the heart of the project.
4. Exposes `apps.${system}.<name>` → `program = ${run}/bin/${name}`.

The runner script is pure shell and does, in order:
1. **Parse** `--cpu=`/`--ram=`/`--model=`/`--api-key=`/`--host-port=`/`--profile=` (and the space-separated forms); removes them from `$@`.
2. `mktemp` a per-run dir `$RUN_ROOT`; create a fresh ext4 **store overlay** image
   (10 GiB) — the guest's writable `/nix/.rw-store`.
3. **Port allocation**: choose a free host port in `[2222,5000]` while holding an
   exclusive `flock` (`/tmp/coruscant-alloc.lock`) until QEMU has *actually bound*
   the port. This serializes concurrent launches (a plain `nc -z` probe races →
   two VMs could grab the same port).
4. Write a per-instance `args` file (one QEMU argv token per line) and set
   `CORUSCANT_EXTRA_ARGS_FILE`. These args are appended by
   `microvm.extraArgsScript` to QEMU at launch. Injected dynamically:
   - `-netdev user,id=net0,hostfwd=tcp:127.0.0.1:<port>-:22`
   - `-drive id=vd0,...file=$OVERLAY_IMG` (store overlay)
   - `-qmp unix:$QMP_SOCK`
   - `-fsdev`/`-device virtio-9p-device,...,mount_tag=host-shared` (project share)
   - `-m <ram>M -smp <cpu>` ← how `--cpu`/`--ram` override work
5. Launch `$RUNNER` headless, wait for the port to bind, then wait for SSH.
6. Interactive (`$# == 0`) or one-shot (`else`) branch:
   - **One-shot**: `REMOTE_CMD="$(printf '%q ' "$@")"` (arg-boundary safe → quoting is
     preserved), joins as
     `export PATH=...; cd /shared && <REMOTE_CMD>`, runs via `sshpass ssh`.
     With a local TTY it adds `-t` (so TUIs like `opencode run` render/stream);
     in a pipe/CI it stays raw. Exit code is captured and propagated **after** teardown.
   - **Interactive**: plain `sshpass ssh` login session.

### Stream contract (important)

- **Guest output** → `stdout` (data).
- ALL `[coruscant] ...` lifecycle messages / errors → `stderr`.
So `nix run .#research -- cmd ... | jq` yields clean data on stdout.

### `hosts/<host>/system/microvm.nix`

Critical decisions baked into the image that you MUST understand before editing:

- `storeOnDisk = true` → the Nix store is a read-only **erofs disk image**
  (`microvm-store-disk.erofs`), NOT a live 9p share of the host `/nix/store`.
- `shares = []` and `interfaces=[]; volumes=[]; forwardPorts=[]; socket=null`:
  these are all injected dynamically by the runner. **Do not re-add shares.**
- Why: microvm emits `-numa` + `-object memory-backend-memfd` whenever ANY share
  exists; that shared-memory NUMA topology makes QEMU reject `-m` overrides
  ("total memory for NUMA nodes should equal RAM size"). The `storeOnDisk` +
  empty-shares refactor is what makes `--ram` overridable.
- `qemu.extraArgs` holds the **static** net/blk devices in **non-PCI** form
  (`virtio-net-device`, `virtio-blk-device`) because with no shares/graphics the
  machine runs `pcie=off` (devType = "device"). Don't switch them back to `-pci`
  or add `romfile=` — the machine won't accept PCI here.
- `writableStoreOverlay = "/nix/.rw-store"` stays. The runner injects the nix
  store overlay as a fresh 10 GiB ext4 image, and `fileSystems."/nix/.rw-store"`
  (in `system/default.nix`) mounts it on `/dev/vdb` (`/dev/vda` is the erofs
  store), so the writable `/nix/store` overlay is **disk-backed** — not the
  RAM-backed tmpfs root. **Do not remove that mount**: without it, heavy nix/RE
  work (e.g. `nix shell -p ...`) fills the tmpfs → ENOSPC everywhere in the guest.

### `hosts/<host>/system/default.nix`

- Host-specific: hostname, nix settings, openssh root login, r2mcp, docker, tmpfiles.
- `fileSystems."/nix/.rw-store"` mounts the injected ext4 overlay disk on
  `/dev/vdb` (disk-backed writable store, see above).
- `fileSystems."/shared"` mounts the 9p share tagged `host-shared` (added manually
  here because microvm can't declare shares without reintroducing NUMA). On
  `reverse` it has the extra `"ro"` option.
- `hosts/<host>/home/root/...` = home-manager for root: `opencode` config
  (`dotfiles/opencode/opencode.jsonc`, default model `coruscant/coruscant-default`
  = provider `coruscant` on `localhost:11434/v1`, i.e. the host's gateway),
  `bash_profile` (cd /shared + herdr), packages (radare2, neovim, oh-my-opencode).
- `hosts/common/opencode-home.nix` (home-manager module, all hosts): installs
  `opencode` behind a launcher plus `oc` (a symlink to it - real executables,
  not shell aliases, so one-shot runs and herdr get them too). The launcher
  turns the runner's `--model` (`/run/coruscant/model`, or `CORUSCANT_MODEL`)
  into opencode's `model`/`small_model` on the `coruscant` provider and
  `--api-key` into its `apiKey`, through `OPENCODE_CONFIG_CONTENT` (merged
  over the baked config). Don't add
  `opencode` to a host's `home.packages` again (bin collision). `--host-port`
  needs nothing here: the guest side is always `localhost:11434`. The baked
  config sets `disabled_providers: ["opencode"]`, removing the opencode-hosted
  free models (big-pickle, `*-free`) from the model picker. opencode 2 runs a
  background server that reads the inline config once at start: fine within a
  VM run (the files are written before any launch), but a hand-exported
  `CORUSCANT_MODEL` needs `opencode service restart`.
- `hosts/common/host-port-forward.nix` (all hosts): `host-port-forward-11434`
  socat relay, guest `127.0.0.1:11434` -> slirp `10.0.2.2:11434` (= host loopback),
  so the host's model server (Ollama...) is `localhost:11434` in the guest.
- `hosts/forensic/` additionally has:
  - `system/dfir.nix`: DFIR toolset wired into `environment.systemPackages`
    (nixpkgs packages + custom derivations from `hosts/forensic/dfir/`).
  - `home/root/dotfiles/history.d/`: exegol-style per-tool example command
    files, seeded into root's bash history on interactive login.
  - `home/root/dotfiles/opencode/skills/`: autonomous-analyst skills
    (`dfir-workflow`, `findings-verification`, `dfir-report`, ...) and a
    forensic-specific `AGENTS.md` (the autonomous analyst reads artifacts from
    `/shared` and writes its typst report back to `/shared`).
  - `dfir-autonomous` (home package): runs **omo standalone** (oh-my-openagent, telemetry off) as the DEFAULT autonomous harness; opencode remains the interactive/collaborative harness behind herdr.
  - `follow.py` (home, also the `dfir-follow` command): live one-line-per-event
    feed of omo's session transcripts (`~/.omo/agent/sessions/**/*.jsonl`,
    appended as omo goes; `omo -p` itself prints nothing until the end).
    `dfir-autonomous` runs it with `--new --stderr` for the whole run (all
    attempts) and stops it in its EXIT trap (SIGTERM = print the rest, exit);
    `CORUSCANT_FOLLOW=0` disables. Feed on stderr, final answer on stdout:
    keep the stream contract. Test: `python3 tests/dfir-follow.py`.
  - Interface mode (`ui_mode`: stdin and stdout are terminals, generated omo
    config, `CORUSCANT_UI` != 0): an attempt is a session held by omo's host,
    with omo's own interface attached in the pane. `ui_attempt` runs
    `host-attempt.py` under `supervise.py` in the background (`omo host
    session open --socket /run/coruscant/omo-<pid>-<rand>.sock --prompt
    @file`, then polls `omo host session state` every 10 s until the
    lifecycle is `done`/`failed`/`cancelled` twice in a row with nothing
    queued; prints the last assistant text; exit 0 only for `done`) and
    `omo --attach <socket> --session <durable id>` in the foreground, killed
    when the attempt ends (then `stty sane` + screen reset). The host is
    started by `open` inside the attempt's systemd unit, so it dies with the
    cgroup; hence one socket per attempt. `/quit` in the interface leaves the
    session running: the script then waits, Ctrl-C gives 130. No text feed in
    this mode (it would garble the interface). A hosted session takes no
    command line, so the generated `settings.json` gets `extensions:
    [bounded-output.mjs, tool-allowlist.mjs]`; the latter applies
    `~/.omo/coruscant-tools` (the local profile's 7 tools) with
    `pi.setActiveTools` at `session_start`. omo admits a session against ALL
    tool schemas before that (54164 > 49152, "cannot start"), so the local
    profile also sets `compaction.speculativeEnabled: false` in this mode
    (drops one 8192 reserve -> 45972); requests then measure ~10k prompt
    tokens, as with `--tools`. Do not start the host yourself (`--listen`,
    `--internal-rpc-host-supervisor`): `host session open` refuses it
    (`capability`). Socket paths must stay under 103 bytes. Validated in a
    VM with the local profile (message typed in the interface taken into
    account, auto-close, `/quit` + Ctrl-C); not yet with `remote`, a resume,
    or a full default mission.
  - `drive.py` (home): fallback when `CORUSCANT_UI=0` on a terminal (`[ -t 0 ]`, `CORUSCANT_STEER=0`
    disables) each attempt runs `omo --mode rpc` instead of `omo -p`, still
    under `supervise.py`. It sends the mission as a `prompt`, relays each line
    typed by the operator as a `steer` (delivered at the next tool boundary),
    and keeps print mode's contract: final answer alone on stdout, exit 0 only
    when the `session_lifecycle` state settles on `done` with no queued
    message (`failed`/`cancelled` -> 1; omo gone first -> the supervisor's
    code, so 75/130 still work). `waiting_children` is not an end, so
    delegated tasks are waited for. `Permission required` dialogs are
    auto-allowed, other dialogs are shown and answered by the next typed line
    (cancelled after 120 s). Without a terminal the print-mode line is used
    unchanged. Test: `python3 tests/dfir-drive.py`; the path through
    `systemd-run --pipe` has not been run in a VM yet.
  - Keyword prefix (remote profile): every prompt that starts a session -
    default, custom and resume missions - begins with `mass ulw loop `
    (`mission_prefix`), omo's keyword for its `mass-ulw` and `ulw-loop`
    skills (checked: the plugin adds one `omo-mass-ulw:skill-pointer` and one
    `omo-ulw-loop:skill-pointer` entry, ~700 tokens). Keep it FIRST in the
    prompt. A rule tells the agent to skip ulw-loop's git worktree/merge
    steps (`/shared` is not a repository). Never in the local profile: both
    skills need the workflow/task tools and eval cells its allowlist lacks.
    The remote retry text says "delegate only checks that are still
    missing" instead of "do not delegate".
  - Delegation (remote profile, default mission only): omo's own prompt
    delegates "only when the parallelism gain beats spawn and coordination
    overhead", and a strong model ran the whole default mission alone (72
    tool calls, one zoe node). The mission therefore carries
    `delegation_rule`: triage by the main agent, then omo's `mass-ulw` skill
    for per-domain child agents (max 6, one per domain, handoff files under
    `/shared/analysis`), a verification wave, correlation and report kept by
    the main agent, spawning pre-authorized. `CORUSCANT_DELEGATE=0` removes
    it. Resume missions still say "do not delegate". The "never end your turn
    while a task runs" rule is now only added in print mode (no terminal or
    `CORUSCANT_STEER=0`). Not yet run on a real case.
  - `zoe` (flake input `zoetrope` = github:Yunor743/zoetrope, fork with a
    senpi/omo provider): TUI flow graph of a session. Run from a herdr pane
    (`HERDR_PANE_ID` set, stdin a TTY), `dfir-autonomous` splits a pane to the
    right (`herdr pane split`, id parsed from its JSON reply and kept in
    `/run/coruscant/zoe-pane`) and starts `zoe` there (`herdr pane run`); a
    later run reuses the pane and restarts zoe only if `herdr pane
    process-info` no longer shows it. zoe follows the project's newest
    session by itself. `CORUSCANT_ZOE=0` disables; never in one-shot runs (no
    herdr). With the `local` profile the graph is a single node; sub-agents
    appear with `--profile=remote`.
  - Generated-config marker: `dfir-autonomous` touches
    `/root/.omo/.coruscant-generated` after writing the omo config and only
    treats `~/.omo/{omo.jsonc,agent/models.json}` as a hand-written config
    when the marker is absent. omo rewrites both files itself, so without the
    marker the SECOND run of a VM session took the generated config for a
    user one: no regeneration, no tool allowlist, and omo refused to start
    ("context window is 49152 tokens and starting needs 54164").
  - `dfir-inventory` (system package): prints the per-tool integration report
    (tool / status / version / binary).
  - `COLLECT.md` + `collect/{windows,linux,macos,mobile,kit-manifest}.md`:
    acquisition-side procedure (build your own USB collection kit, collect on
    the target, hand off to `/shared`). Documentation only: never commit
    collection binaries (KAPE/DumpIt licences forbid redistribution);
    versions and SHA-256 of the reference kit live in `kit-manifest.md`.

## Build / verify

- Evaluate: `nix flake show`
- Build a config's runner: `nix build --impure --expr 'let f = builtins.getFlake "<abs path>"; in f.nixosConfigurations.research.config.microvm.runner.qemu'`
- `writeShellApplication` runs `shellcheck` in its checkPhase — a broken shell
  script fails the build (good early feedback).
- Quick VM self-tests (each boots a VM, ~1-2 min):
  - `nix run .#research -- ls /shared`
  - `nix run .#research -- --cpu=2 --ram=4096 bash -c 'echo cpu=$(nproc); echo memMB=$(awk "/MemTotal/{print \$2/1024}" /proc/meminfo)'`
  - `nix run .#research -- opencode run "dis bonjour"` (needs `nix run .#gateway -- <upstream>`
    running on the host: the default model is `coruscant-default` on host port 11434)

## Pitfalls / gotchas

- **Don't re-add `microvm.shares`** — it breaks `--ram` (see above) and also
  makes evaluation depend on a ro-store share.
- **Nix string escaping** in `flake.nix`: inside `''...''`, `${...}` is Nix
  interpolation (must be `''${...}` for shell). Using a bare `${CPU_N}` in the
  shell body is a real bug (it interpolates at eval time → "undefined variable").
- **`nix build .#apps...program`** fails with a string-context/placeholder error
  in this Nix version (because `program` has a `/bin/...` suffix); use
  `nix run` involved or build the underlying derivation via its store path.
- **SSH pty**: `opencode run` (and herdr) hang/emit nothing without a TTY. The
  runner adds `-t` only when `[ -t 0 ]`. Never force herdr in non-interactive use.
- **Secrets**: opencode runs with `model: coruscant/coruscant-default`, served
  key-less by the host's gateway on port 11434 (the provider key stays on the
  host). Without a gateway (or a server exposing a model named
  `coruscant-default`) on that port, opencode has no usable default model.
  Do not inject the host's `~/.local/share/opencode/auth.json` into the VM; the
  guest is meant to be credential-less.
- **Concurrency**: each run is fully isolated (port + overlay + QMP socket + 9p
  share). Two `nix run` can coexist; the `flock` prevents port races. The shared
  project dir (`/shared`) is the only thing shared between concurrent instances.
- **Default app**: `nix run .#` runs the gateway (same as `.#gateway`), NOT a
  VM host.
  VM hosts are `nix run .#research`, `.#reverse`, `nix run --impure .#forensic`.
- **Gateway app**: `nix run .#gateway -- [--key KEY] [--default-model M] <upstream> [<listen>]`
  (crates/gateway, axum + reqwest/rustls) is a host-side transparent HTTP
  reverse proxy: it listens on `127.0.0.1:11434` by default (the port relayed
  into every guest) and forwards every path, streaming included, to a remote
  LLM service (OpenAI-compatible, Ollama, LiteLLM, OpenRouter), replacing
  `Authorization` with `Bearer KEY` when a key is given (`--key` or
  `CORUSCANT_GATEWAY_KEY`; deliberately NOT `CORUSCANT_API_KEY`, which the
  runner injects into the guest). The key never enters the VM and is never
  printed. Upstream parsing (`parse_upstream`): bare PORT -> `127.0.0.1:PORT`;
  no scheme -> https for a domain without port / port 443, else http; IP or
  localhost without port -> 11434; a trailing `/v1` is stripped and incoming
  paths appended to the rest (`openrouter` / `openrouter.ai` -> prefix `/api`).
  The single non-transparent feature is the `coruscant-default` model
  (`ALIAS`): always inserted FIRST in `GET /v1/models` (and Ollama's
  `/api/tags`) as a copy of the target's entry, and POST JSON bodies whose
  top-level `model` is the alias are re-serialised with the real model
  (serde_json `preserve_order`: key order is kept). Target =
  `--default-model`, else the upstream's first `/v1/models` id, resolved once
  (startup probe, else first need) and then fixed for the process lifetime.
  Every guest harness targets that name: baked opencode config
  (`coruscant/coruscant-default`), and `dfir-autonomous` picks it when listed
  (else the first model, for a plain server without gateway). Other bodies
  are never parsed. It refuses an upstream equal to its own listen socket. Pure build (no
  `--impure` needed). Test with `cargo test` in `crates/gateway`.
- **No host config injection**: the former `~/.coruscant` /
  `CORUSCANT_SECRETS_DIR` secrets share (`host-secrets` 9p, `/mnt/secrets`,
  `harness-config-link`) and the `coruscant init`/`status` CLI were removed.
  Provider, key and model are chosen on the host with the gateway; guests get
  no credentials and no host-provided harness config. Don't reintroduce it:
  a user opencode config replacing the baked one silently dropped the
  `coruscant` provider and re-enabled opencode's free models.
- **`--profile=local|remote`** (runner -> `/run/coruscant/profile`, or
  `CORUSCANT_PROFILE` in the guest; default `local`) selects how
  `dfir-autonomous` generates the omo config. EVERYTHING described below as
  the "generated local config" (HAProxy queue on 11435, concurrency 1, memory
  off, 7-tool allowlist, codemode off, 49152 context, compaction sizes) is the
  `local` profile and must stay as is: each limit answers an observed failure
  on a single-GPU server. `remote` (strong hosted model behind the gateway)
  writes instead: provider `baseUrl` on 11434 (no queue), `contextWindow` /
  `maxTokens` from the `/v1/models` entry (`context_length`,
  `top_provider.max_completion_tokens` capped at 32768; else 128000 / 16384 -
  the gateway's `coruscant-default` entry is a copy of its target's, so it
  carries them), omo's default request timeouts (5 min; the 30-min ones are local-profile
  only, `settings.json` holds just `defaultModel`), agents and
  categories still pinned to the gateway model, and no `--tools` allowlist
  (delegation works). Validated on OpenRouter with a 2-sub-agent mission.
  Print mode exits when the main agent ends its turn, even with delegated
  tasks still running ("N background task(s) keep running under session"),
  and the supervisor then kills them: `run_with_resume` tees omo's stdout,
  turns that message into rc 75 (resume), and the remote missions carry a
  rule telling the agent to block on its tasks. Task children live in
  `~/.omo/agent/projects/*/senpi-task/children/<task>/sessions/` (not under
  `sessions/`): `follow.py` tails them and `save_logs` copies `projects/` next
  to `sessions/` so `zoe` finds them. `supervise.py`'s repeated-call detection
  only reads root sessions.
- **`--host-port=N`** (runner, all hosts; default 11434) changes the HOST
  port behind the guest's `localhost:11434`. Like `--model`, it is written
  once SSH is up (`/run/coruscant/host-port`), then the runner restarts
  `host-port-forward-11434`, whose script reads that file. The guest side is
  always 11434: opencode/omo configs never change. The forensic HAProxy queue
  targets the guest relay (`127.0.0.1:11434`), not `10.0.2.2` directly, so the
  override applies to it as well - keep it that way.
- **Host port 11434 is relayed guest-side** (socat to slirp's `10.0.2.2`), not
  via `hostfwd` (that is host->guest only). `dfir-autonomous` writes
  `/root/.omo/{omo.jsonc,agent/models.json,agent/settings.json}` for a `local`
  provider on it (placeholder `apiKey`: omo hides providers without
  credentials) unless an omo config already exists in `/root/.omo` (hand-written in the VM) - detection runs
  BEFORE `omo setup`, which writes into `~/.omo` itself.
  The generated forensic provider uses `127.0.0.1:11435/v1`: HAProxy in
  `hosts/forensic/system/default.nix` queues complete HTTP requests to the
  guest relay `127.0.0.1:11434` (-> host), with `maxconn 1` and server connections closed after each
  response. This includes SSE streams and prevents local inference batching
  from exhausting VRAM (observed Strata batch OOM followed by BGEN slot errors).
  Generated omo task concurrency is 1 and memory sidecars are disabled; case
  notes remain on `/shared`. User configs retain their own settings. The raw
  port 11434 relay remains available to other clients and is not serialized.
  Validate the queue with `python3 tests/local-model-queue.py /path/to/haproxy`.
  `--model=NAME` is written by the runner (one extra ssh once SSH is up) to
  `/run/coruscant/model` - a file, so it reaches one-shot AND interactive runs;
  it beats the user omo config. No `--model`: `coruscant-default` when
  served (gateway), else the first model of `/v1/models`.
  `--api-key=KEY` / `CORUSCANT_API_KEY` (host env) -> `/run/coruscant/api-key`,
  piped over ssh STDIN (never an argv, never printed); used as Bearer for
  `/v1/models` and as the omo `local` provider `apiKey` (else placeholder `local`).
  The generated `settings.json` raises omo's request / stream-start / idle
  timeouts (`retry.provider.timeoutMs`, `retry.provider.streamStartTimeoutMs`,
  `httpIdleTimeoutMs`) and `compaction.summarizationMaxDurationMs` to the
  30-min ceiling: with the 5-min defaults a slow local model aborts long
  investigations ("The operation was aborted.") once the context reaches ~50k
  tokens, and compaction is rejected so the context never shrinks.
  `retry.provider.streamRetryTimeoutMs` (30 s liveness cap of the retry after a
  stream timeout) is raised too and `keepAliveTimeoutMs` is disabled. Any
  remaining failed request still makes omo abandon the session, so
  `dfir-autonomous` resumes it (new omo session told to continue from
  `/shared/analysis`) up to `CORUSCANT_MAX_RESUMES` (default 3) times until
  `/shared/report/report.pdf` exists; omo logs are always copied to
  `/shared/analysis/omo-logs/<UTC timestamp>/` (EXIT trap).
  The default mission requires omo exit 0 and a newly written PDF validated with `pdfinfo`;
  exit 0 without that report triggers a resume and exhausted retries fail.
  Custom missions retain exit-status semantics. Later default launches inspect
  existing analysis outputs before rerunning tools. Logs are also saved after
  each attempt. `CORUSCANT_MAX_RESUMES` accepts integers from 0 to 999.
  `home/root/supervise.py` runs each attempt in a transient systemd service;
  stopping it kills the complete cgroup, including detached RPC workers.
  Default missions resume with a focused instruction after 5400 seconds without
  content changes in CASE.md, findings/, analysis/timeline.csv or report/.
  `CORUSCANT_PROGRESS_TIMEOUT` is a guest variable (0 disables; custom missions
  default to 0). Reads, logs and parser output alone do not reset this timer.
  Four consecutive identical eval/bash/read/grep calls in a new session also
  stop the attempt; descriptions are excluded from comparison. Explicit wait
  tools are excluded. Default retries must draft and compile the report before
  new exploration, preserving uncertainty instead of inventing findings.
  After exhausted default retries with generated local configuration,
  `report-snapshot.py` makes one tool-free model request over a bounded evidence
  packet, validates source references, and renders escaped text with Typst.
  Its output is `report/partial-report.pdf`, explicitly incomplete; the original
  failure code is retained. It never replaces a completed `report.pdf`.
  Exit 130/143 is an operator stop and must not trigger a retry.
  `bounded-output.mjs` limits text returned to the model to 12,000 characters
  per tool result and archives the full content in analysis/tool-output/.
  It preserves tool errors and metadata. Test with `node tests/bounded-output.mjs`.
  Generated local settings set `disabledBuiltinExtensions: ["codemode"]`.
  The local runner uses a strict shell/file tool allowlist (bash, read, write,
  edit, grep, find, ls), excluding delegation schemas that consumed 18k tokens.
  This applies only to generated local config; user omo configs are unchanged.
  Local model entries cap `contextWindow` at 49152 and `maxTokens` at 8192;
  compaction reserves 8192 tokens and retains 4096 recent tokens. Four collect_2
  attempts repeated successful calls around 48-56k tokens; earlier compaction
  is being tested to avoid that range, not a claim that the model is fixed.
  The initial omo prompt already uses about 27k tokens, so a 24k compaction
  threshold would be below the fixed prompt itself.
  Native bash/read/write/edit calls then work directly; repeatedly malformed
  JavaScript wrappers caused actual collect_2 loops. Custom configs keep their
  own tool settings. The guest includes nix-ld for omo's downloaded ELF helpers
  and bubblewrap for components that need it.
  For auto-configured Strata only (`/health` reports service=strata), model
  samplingParams disable thinking so summaries have answer text; observed empty
  compaction replies otherwise abort the session despite successful HTTP calls.
  omo also kills an `eval` cell that exhausts its run budget and the kill
  aborts the whole session (collect_2: `chainsaw hunt` over all EVTX in a
  900 s cell). `dfir-autonomous` exports `SENPI_CODEMODE_RUN_BUDGET_SECONDS=14400`
  and every mission (and the guest AGENTS.md, rule 5) tells the agent to run
  long tools via bash in the background.
- **`forensic` needs `--impure`**: EZ Tools (`hosts/forensic/dfir/p1/eztools.nix`)
  are fetched with hashless `builtins.fetchurl` at eval time, because upstream
  re-publishes mutable URLs (`net/<Tool>.zip`) with no checksums - any pinned
  hash breaks on the next release. Pure eval fails with "fetchurl requires a
  sha256 argument". Don't re-add hashes; `research`/`reverse` stay pure.
- **Python envs must stay on binary-cached interpreters**: Hydra only builds the
  package sets of `python3` (3.14) and `python313`. Anything on `python312` is
  compiled on the user's machine *with its test suites*, and a single
  timing-flaky test (seen: `httpcore2` under `flow-record` for dissect) breaks
  `nix run` for everyone. dissect is on `python313` (its extras are disabled on
  3.14), oletools on `python3`. peepdf is the only `python312` holdout
  (`future` refuses >= 3.13); its two uncached deps (`jsbeautifier`,
  `editorconfig`) are built with `doCheck = false`. When adding a python tool,
  check `nix build --dry-run`: no `python3.12-*` derivation should be built.
- **`/shared` mount options matter for big artifacts**: `cache=readahead` +
  `msize=1048576` (the kernel clamps it to 512000 on virtio). With the former
  `msize=65536` and no cache, every `read()` was one synchronous 9p round trip:
  `sha256sum` (32 KB buffers) got 5-9 MB/s on a 61 GB RAM dump and an
  investigation stalled for hours. Measured after the change on a 3 GB file:
  ~500 MB/s with 4 KB reads. Don't drop these options. Related mission rules
  (`long_tools_rule`, guest AGENTS.md rule 5): tracked background commands
  (`run_in_background`) instead of `nohup ... &` (detached jobs were killed
  silently in a hosted omo session; cause not identified), wait loops that
  stop when the watched process is gone, one reader at a time on multi-GB files.
- Guest root SSH password: `coruscant` (used by `sshpass` in the runner).

## Keep in sync

If you change semantics above, update BOTH the README and this file. The systemd
interactive one-shot contract, stream contract, resource overrides, and the
"why shares are dynamic" rationale are the docs agents most often need.
