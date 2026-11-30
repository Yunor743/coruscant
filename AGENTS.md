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
1. **Parse** `--cpu=`/`--ram=`/`--model=`/`--api-key=` (and the space-separated forms); removes them from `$@`.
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
  (`dotfiles/opencode/opencode.jsonc`, default model `opencode/big-pickle`),
  `bash_profile` (cd /shared + herdr), packages (radare2, opencode, neovim, oh-my-opencode).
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
  - `dfir-inventory` (system package): prints the per-tool integration report
    (tool / status / version / binary).

## Build / verify

- Evaluate: `nix flake show`
- Build a config's runner: `nix build --impure --expr 'let f = builtins.getFlake "<abs path>"; in f.nixosConfigurations.research.config.microvm.runner.qemu'`
- `writeShellApplication` runs `shellcheck` in its checkPhase — a broken shell
  script fails the build (good early feedback).
- Quick VM self-tests (each boots a VM, ~1-2 min):
  - `nix run .#research -- ls /shared`
  - `nix run .#research -- --cpu=2 --ram=4096 bash -c 'echo cpu=$(nproc); echo memMB=$(awk "/MemTotal/{print \$2/1024}" /proc/meminfo)'`
  - `nix run .#research -- opencode run "dis bonjour"` (needs net; big-pickle works WITHOUT auth)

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
- **Secrets**: opencode runs with `model: opencode/big-pickle` (free, no auth).
  Do not inject the host's `~/.local/share/opencode/auth.json` into the VM; the
  guest is meant to be credential-less.
- **Concurrency**: each run is fully isolated (port + overlay + QMP socket + 9p
  share). Two `nix run` can coexist; the `flock` prevents port races. The shared
  project dir (`/shared`) is the only thing shared between concurrent instances.
- **Default app**: `nix run .#` runs the `coruscant` Rust CLI (crates/coruscant),
  NOT a VM host - it manages the harness configuration directory
  (`init`/`status`, resolved from `$CORUSCANT_SECRETS_DIR` else `~/.coruscant`).
  VM hosts are `nix run .#research`, `.#reverse`, `nix run --impure .#forensic`.
- **Secrets share (forensic)**: when `$CORUSCANT_SECRETS_DIR` (default
  `~/.coruscant`) exists, the runner injects a second read-only 9p share
  (`mount_tag=host-secrets`, `fsdev id=fs2`) mounted at `/mnt/secrets`; the
  `harness-config-link` service symlinks the omo/opencode provider configs into
  `/root`. `/root` is ephemeral - the links are recreated every boot. Without
  the directory nothing is injected (credential-less default).
- **Host port 11434 is relayed guest-side** (socat to slirp's `10.0.2.2`), not
  via `hostfwd` (that is host->guest only). `dfir-autonomous` writes
  `/root/.omo/{omo.jsonc,agent/models.json,agent/settings.json}` for a `local`
  provider on it (placeholder `apiKey`: omo hides providers without
  credentials) unless the user linked their own omo config - detection runs
  BEFORE `omo setup`, which writes into `~/.omo` itself.
  `--model=NAME` is written by the runner (one extra ssh once SSH is up) to
  `/run/coruscant/model` - a file, so it reaches one-shot AND interactive runs;
  it beats the user omo config. No `--model`: first model of `/v1/models`.
  `--api-key=KEY` / `CORUSCANT_API_KEY` (host env) -> `/run/coruscant/api-key`,
  piped over ssh STDIN (never an argv, never printed); used as Bearer for
  `/v1/models` and as the omo `local` provider `apiKey` (else placeholder `local`).
  The generated `settings.json` raises omo's request / stream-start / idle
  timeouts (`retry.provider.timeoutMs`, `retry.provider.streamStartTimeoutMs`,
  `httpIdleTimeoutMs`) and `compaction.summarizationMaxDurationMs` to the
  30-min ceiling: with the 5-min defaults a slow local model aborts long
  investigations ("The operation was aborted.") once the context reaches ~50k
  tokens, and compaction is rejected so the context never shrinks.
- **`forensic` needs `--impure`**: EZ Tools (`hosts/forensic/dfir/p1/eztools.nix`)
  are fetched with hashless `builtins.fetchurl` at eval time, because upstream
  re-publishes mutable URLs (`net/<Tool>.zip`) with no checksums - any pinned
  hash breaks on the next release. Pure eval fails with "fetchurl requires a
  sha256 argument". Don't re-add hashes; `research`/`reverse` stay pure.
- Guest root SSH password: `coruscant` (used by `sshpass` in the runner).

## Keep in sync

If you change semantics above, update BOTH the README and this file. The systemd
interactive one-shot contract, stream contract, resource overrides, and the
"why shares are dynamic" rationale are the docs agents most often need.
