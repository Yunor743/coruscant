
# Coruscant

A framework providing sandboxed & autonomous AI Agents that collaborate with humans for augmented cybersecurity practitioner

## Hosts

| Host | App | Project dir (`/shared`) | Purpose |
|---|---|---|---|
| `research` | `nix run .#research` | read-write | Human-augmented analysis with an AI collaborator (herdr) |
| `reverse` | `nix run .#reverse` | read-only | Autonomous code review / RE on the shared project |
| `forensic` | `nix run --impure .#forensic` | read-write | **DFIR workstation**: full forensic toolset (logs, memory, disk, timeline, network, mobile) + an autonomous analyst mode that reads the case artifacts from `/shared` and writes a typst investigation report back to `/shared` (see `docs/DFIR-INTEGRATION.md` for the tool inventory) |

## Features
- Sandboxing using [microvm.nix](https://github.com/microvm-nix/microvm.nix)
- Unrestricted & autonomous agents via [omo](https://github.com/code-yeongyu/oh-my-openagent)
- Collaborate with AI using [herdr](https://herdr.dev/)

## Coruscant CLI

`nix run .#` (the default app) runs a small Rust CLI that manages the harness
configuration directory (opencode + omo provider configs: API keys, base
URLs, models) mounted read-only into the VMs:

```bash
nix run .# init      # create ~/.coruscant skeleton (never overwrites existing files)
nix run .# status    # resolved dir, files present/missing, VM link mapping
```

## One-liners

### On NixOS (with flakes)

```bash
nix run github:Yunor743/coruscant#reverse
```

For the DFIR variant:

```bash
nix run --impure github:Yunor743/coruscant#forensic
```

`--impure` is required for `forensic` only: the EZ Tools zips are re-published
upstream under the same URLs with no checksums, so they are fetched without a
hash at evaluation time (see `hosts/forensic/dfir/p1/eztools.nix`). `research`
and `reverse` stay pure.

### On others *nix distros

```bash
sudo docker run -v $(pwd):/workspace -w /workspace --rm -it --device /dev/kvm --privileged nixos/nix nix run --extra-experimental-features 'nix-command flakes' github:Yunor743/coruscant#reverse
```

The app boots the MicroVM headless and connects you via SSH on a free dynamic port (`localhost:2222` and up, reported on launch) for a smooth interactive session.
Multiple instances can run concurrently: each one gets its own SSH port, QMP socket, and a fresh writable-store overlay in `$TMPDIR/coruscant-<name>-<hash>/`.
Type `exit` to leave; the VM shuts down automatically.
Boot logs are kept per-instance in the same directory for debugging.

### One-shot mode

Pass a command after `--` to run it inside the VM as soon as it boots; the VM
shuts down automatically when the command finishes and the command's exit code is propagated:

```bash
nix run .#research -- opencode run "inspect this codebase"
nix run .#research -- uname -a
nix run .#research -- ls /shared
❯ nix run /home/talion/Desktop/coruscant/coruscant#research -- --cpu=2 --ram=4096 opencode run "how much RAM and CPU this machine have ?"

```

The command runs in `/shared` (the directory `nix run` was launched from, shared via 9p) with `opencode` and other home packages on `PATH`. No extra arguments keeps the interactive session mode.

#### Autonomous mode (forensic)

On the forensic host the default autonomous harness is the **omo standalone
orchestrator** (oh-my-openagent, telemetry disabled):

```bash
nix run --impure .#forensic -- dfir-autonomous "analyse the case artifacts in /shared and write the typst report to /shared/report"
# no mission? dfir-autonomous runs a default end-to-end DFIR investigation
# (triage -> analysis -> cross-validated findings -> typst report in /shared/report)
nix run --impure .#forensic -- dfir-autonomous
```

Interactive collaboration stays on `opencode` + herdr (no command after `nix run --impure .#forensic`).

#### Provider configuration (API keys / base URLs)

The VM is credential-less by default. To inject provider configuration for
omo and opencode, initialize the configuration directory with the coruscant
CLI, fill in your keys, and run - the directory is mounted **read-only** at
`/mnt/secrets` and linked into root's home at boot:

```
~/.coruscant/
  omo/omo.jsonc            # optional: model_profile / agents / categories
  omo/agent/auth.json      # provider API keys: {"openrouter": {"type": "api_key", "key": "..."}}
  omo/agent/models.json    # providers + baseUrl + models (custom endpoints, LiteLLM proxies...)
  omo/agent/settings.json  # defaultModel / defaultThinkingLevel
  opencode/auth.json       # opencode provider keys
  opencode/opencode.jsonc  # optional: overrides the baked opencode config
```

```bash
nix run .#            # coruscant CLI (default app)
nix run .#coruscant   # same, explicit
nix run --impure .#forensic -- dfir-autonomous   # no CORUSCANT_SECRETS_DIR needed once ~/.coruscant exists
```
Override the location with `CORUSCANT_SECRETS_DIR`. Without the directory the
runner injects nothing and the VM boots credential-less.

#### Local models (port 11434)

Every VM reaches the host's `127.0.0.1:11434` (Ollama, or any OpenAI-compatible
server) as `localhost:11434`, automatically - nothing to configure. On
`forensic`, `dfir-autonomous` points **every omo agent** (main profile, agents,
categories, memory) at it and declares all served models. Model choice, in
order: `--model=NAME` on the `nix run` line (must be served on 11434), then a
user omo config in `~/.coruscant/omo/` (`omo.jsonc` or `agent/models.json`),
then the first model of `/v1/models` (Ollama: the most recently pulled). With
no model on 11434, `dfir-autonomous` exits with an explicit error; a model that
does not advertise tool calls only gets a warning.
The API key (`--api-key=KEY` or `CORUSCANT_API_KEY`) is sent as
`Authorization: Bearer` to the server and set as the omo provider key; it is
piped to the VM over ssh stdin (`/run/coruscant/api-key`, mode 600), never
printed.
omo's request and compaction timeouts are raised to 30 min for this local
provider, so long investigations on a slow local model are not aborted.

```bash
nix run --impure .#forensic -- --model=qwen3.8:27b dfir-autonomous
nix run --impure .#forensic -- --model qwen3.8:27b   # interactive: dfir-autonomous inside uses it too
# model server behind a key: CORUSCANT_API_KEY keeps it out of shell history / ps
CORUSCANT_API_KEY=sk-... nix run --impure .#forensic -- --model=my-model dfir-autonomous
nix run --impure .#forensic -- --api-key=sk-... --model=my-model dfir-autonomous
```
Small models (≲ 14B) often emit tool calls as plain text: prefer a strong
tool-calling model (e.g. qwen3 27B+).

#### Resource overrides

Tune the per-run VM resources with `--cpu=N` and `--ram=N` (MB, or `Ng`); these flags are removed from the command before it is forwarded to the guest. Defaults are 4 CPUs / 8192 MB RAM.

> This guest needs **~4 GB RAM minimum** to boot reliably (docker/herdr/nodejs/opencode + erofs store); values below that (e.g. `--ram=1024`) typically OOM-kill opencode or fail to mount the store. A warning is printed when `--ram < 4096`.

```bash
nix run .#reverse -- --cpu=8 --ram=16g opencode run "analyse binary"
nix run .#research -- --cpu=2 --ram=2048 ls /shared
nix run .#research -- --cpu=2 --ram=4096 opencode run "how much RAM and CPU this machine have ?"
```

---

## Known issue
Running from a DrvFs path (`/mnt/c/...`) fails because UNIX domain sockets aren't supported on Windows filesystems.
**Workaround:** Run from a native Linux directory:

```bash
mkdir -p ~/tmp && cd ~/tmp
# then run the docker command
```

