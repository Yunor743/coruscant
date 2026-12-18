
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

## Gateway

Every VM reaches the host's `127.0.0.1:11434` as `localhost:11434` and expects
an LLM API there. `nix run .#gateway` (also the default app, `nix run .#`) puts **any** LLM
service on that port:
it connects to the service (OpenAI-compatible, Ollama, LiteLLM, OpenRouter),
adds the API key itself, and serves it locally **without a key** - the key
stays on the host, the VMs remain credential-less.

```bash
nix run github:Yunor743/coruscant#gateway -- [--key <API key>] [--default-model <model>] <upstream> [<listen>]

nix run .#gateway -- 10.0.0.5                          # Ollama on another machine (port 11434)
nix run .#gateway -- --key sk-... llm.example.com:4000 # LiteLLM proxy
nix run .#gateway -- --key sk-or-... --default-model z-ai/glm-5.3-flash openrouter   # = https://openrouter.ai/api/v1
CORUSCANT_GATEWAY_KEY=sk-... nix run .#gateway -- https://api.example.com/v1 127.0.0.1:8080
```

- `<upstream>`: a PORT (`127.0.0.1:PORT`), an IP or DOMAIN with optional
  `:PORT`, or a full URL. Without a scheme: `https` for a domain without port
  (or with port 443), `http` otherwise; an IP / `localhost` without port gets
  port 11434. A trailing `/v1` is optional.
- `<listen>`: `INTERFACE:PORT` (or just `PORT`) opened on this machine,
  default `127.0.0.1:11434`. A non-loopback interface gives key-less access to
  every machine that can reach it (the gateway prints a warning).
- `--key` (or `CORUSCANT_GATEWAY_KEY`, which stays out of `ps` / shell
  history) is sent as `Authorization: Bearer` on every request, replacing
  whatever the client sent. Without a key, requests are relayed unchanged.

The gateway always serves a model named **`coruscant-default`**, listed first
in `/v1/models`: requests naming it are sent to the upstream with the real
model, which is `--default-model <model>` or, when not given, the first model
the upstream lists (resolved once at startup). Every harness in the VMs
(opencode's default model, `dfir-autonomous`) asks for `coruscant-default`, so
the model is chosen in one place, on the host, and no VM config depends on the
provider. On a provider with a large catalogue (OpenRouter), set
`--default-model`: the first listed model is rarely the one you want.

In the VMs, `opencode` (short name: `oc`) only offers the models of that entry
point: the opencode-hosted free models are disabled. `--model=NAME` on the
`nix run` line makes opencode use `NAME` instead of `coruscant-default`
(it must be served on the entry point), `--api-key` is passed along, and
`--host-port=N` moves the entry point to host port `N`.

Apart from that model, the gateway is a transparent reverse proxy: every path (`/v1/...`,
`/api/...`), streamed replies included, is relayed as is. Lifecycle messages
and one line per request go to stderr. Then, in another terminal (add
`--host-port=N` when the gateway listens on a port other than 11434):

```bash
nix run .#research                                   # opencode uses coruscant-default
nix run .#research -- oc run "inspect this codebase" # `oc` = opencode, in every VM
nix run .#research -- --model=qwen3:30b oc run "..." # opencode on another served model
nix run --impure .#forensic -- dfir-autonomous       # same; --model=NAME picks another served model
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

The command runs in `/shared` (the directory `nix run` was launched from, shared via 9p) with `opencode` and other home packages on `PATH`. No extra arguments keeps the interactive session mode. The share is mounted with read-ahead (`cache=readahead`, large `msize`), so tools reading multi-GB artifacts in small buffers (`sha256sum`, `grep`) run at hundreds of MB/s instead of a few.

#### Autonomous mode (forensic)

On the forensic host the default autonomous harness is the **omo standalone
orchestrator** (oh-my-openagent, telemetry disabled):

```bash
nix run --impure .#forensic -- dfir-autonomous "analyse the case artifacts in /shared and write the typst report to /shared/report"
# no mission? dfir-autonomous runs a default end-to-end DFIR investigation
# (triage -> analysis -> cross-validated findings -> typst report in /shared/report)
nix run --impure .#forensic -- dfir-autonomous
```

`dfir-autonomous` sizes omo for a **small local model** by default (one
sequential analyst, shell/file tools only, one request at a time, a 49k-token
working context): each of those limits answers a failure observed on a single
GPU. With a strong hosted model behind the gateway, lift them with
`--profile=remote` on the `nix run` line: omo's full tool set (sub-agent
delegation included), its default concurrency and memory, no request queue,
and the context window the model advertises. Supervision (resume, loop and
stall detection, partial report) is the same in both profiles. Delegation and
parallelism cost noticeably more tokens.

```bash
nix run --impure .#forensic -- --profile=remote dfir-autonomous
```

While it runs, `dfir-autonomous` prints a live feed of what the analyst does
(omo's print mode itself is silent until the final answer): one line per
thought, message, tool call and tool result, on stderr - the final answer
stays alone on stdout. Sub-agents (remote profile) are followed too, their
lines tagged with the task id. `CORUSCANT_FOLLOW=0` (in the guest) turns it off.

```
[omo 02:52:21] … Let's start by reading the dfir-workflow skill and examining /shared
[omo 02:52:21] ▸ bash  ls -la /shared/ && find /shared -maxdepth 2 -type d | head -50  [ctx 10.7k]
[omo 02:52:22] ✓ bash  7 lines, 311 chars
```

With `--profile=remote`, every prompt `dfir-autonomous` sends (default,
custom and resume missions) starts with `mass ulw loop`, omo's keyword for
its `mass-ulw` (dependency-ordered sub-agents) and `ulw-loop` (goal loop with
checkpoints) skills.
With `--profile=remote`, the default mission tells the analyst to delegate:
it does the triage, then runs the per-domain analyses as parallel sub-agents
(omo's `mass-ulw` skill, at most 6 at a time), verifies their findings and
writes the report itself. Sub-agents cost tokens: `CORUSCANT_DELEGATE=0` (in
the guest) keeps a single agent. The `local` profile never delegates.

On a terminal, `dfir-autonomous` shows omo's own interface instead of that
feed: you follow the analyst there and type to it (Enter sends a message, it
is read at the analyst's next step; Escape interrupts the turn). The run
stays autonomous: when the analyst is done the interface closes by itself and
`dfir-autonomous` carries on (report check, resumes, final answer). Leaving
the interface (`/quit`) does not stop the analyst; the run then waits in the
pane, Ctrl-C stops it, and the printed `omo --attach ...` command reopens
the interface from another pane. `CORUSCANT_UI=0` (in the guest) goes back to
the text feed, where a typed line + Enter is still relayed to the analyst
(`CORUSCANT_STEER=0` disables that too). Runs without a terminal (pipes, CI)
always use the feed alone.

In an interactive session (herdr), `dfir-autonomous` also opens a pane on the
right running `zoe`: the session and its sub-agents as a live flow graph
([zoetrope](https://github.com/Yunor743/zoetrope), fork with omo support).
The pane is kept and reused by later runs; `CORUSCANT_ZOE=0` skips it.
`dfir-follow` shows the text feed from any other pane, and both tools re-read
a saved run: `dfir-follow <file.jsonl>` / `zoe <file.jsonl>` on
`analysis/omo-logs/<run>/sessions/--shared--/`.

Interactive collaboration stays on `opencode` + herdr (no command after `nix run --impure .#forensic`).

#### Collecting the evidence (forensic)

The forensic host analyses evidence; collecting it on the compromised
Windows, Linux, macOS or mobile target is documented in
[`hosts/forensic/COLLECT.md`](hosts/forensic/COLLECT.md): how to build your own
USB collection kit from upstream releases (KAPE, DFIR-ORC, FastIR Artifacts,
WinPmem, DumpIt, UAC, AVML, MVT/AndroidQF), the on-site procedure per
platform, and how to hand the result to `/shared`. No collection binary is
shipped in this repository.

#### Provider configuration (API keys / base URLs)

The VMs are credential-less: no provider key or config is injected into them.
Provider, API key and model are chosen on the host, with the [gateway](#gateway)
(`nix run .#gateway -- --key ... --default-model ... <upstream>`); the VMs only
see the key-less `localhost:11434` and its `coruscant-default` model.

#### Local models (port 11434)

Every VM reaches the host's `127.0.0.1:11434` (Ollama, or any OpenAI-compatible
server) as `localhost:11434`, automatically - nothing to configure.
`--host-port=N` on the `nix run` line makes the guest's `localhost:11434` reach
host port `N` instead (e.g. a gateway listening on another port); the guest
side stays 11434, so no guest configuration changes. On
`forensic`, `dfir-autonomous` points **every omo agent** (main profile, agents,
categories) at it and declares all served models. Model choice, in
order: `--model=NAME` on the `nix run` line (must be served on 11434), then a
omo config already present in `/root/.omo` (`omo.jsonc` or `agent/models.json`, written by hand inside the VM),
then `coruscant-default` when served (the gateway), else the first model of
`/v1/models` (Ollama: the most recently pulled). With
no model on 11434, `dfir-autonomous` exits with an explicit error; a model that
does not advertise tool calls only gets a warning.
The API key (`--api-key=KEY` or `CORUSCANT_API_KEY`) is sent as
`Authorization: Bearer` to the server and set as the omo provider key; it is
piped to the VM over ssh stdin (`/run/coruscant/api-key`, mode 600), never
printed.
The generated local provider uses a guest HTTP queue on port 11435 to forward
one complete generation at a time to host port 11434, including streamed replies.
This avoids concurrent generations exhausting a small local server's VRAM.
Only one delegated task runs at a time; background memory sidecars are disabled
for this generated configuration. Durable case notes remain in `analysis/`.
User-supplied omo configurations keep their own provider and concurrency settings.
omo's request and compaction timeouts are raised to 30 min for this local
provider to accommodate slow requests; individual requests can still fail.
If a request still fails, `dfir-autonomous` resumes the investigation from
`/shared/analysis` (up to 3 times, `CORUSCANT_MAX_RESUMES`) until the report
exists, and always keeps omo's logs in `analysis/omo-logs/<timestamp>/`.
The default mission also resumes when omo exits successfully without a new,
readable PDF with at least one page. Success requires both omo exit 0 and that
PDF. Exhausted retries return an error. Existing
analysis outputs are inspected and reused on subsequent launches. Custom missions
use omo's exit status, since they may not request a report.
Default investigations also resume after 90 minutes without a change to
`analysis/CASE.md`, `analysis/findings/`, `analysis/timeline.csv` or `report/`.
Console chatter and repeated reads do not count as progress. The stalled attempt
and its background processes are stopped together; the next attempt prioritizes
written conclusions and a report that states any remaining limitations.
Four consecutive identical eval/bash/read/grep calls also trigger a restart;
explicit wait tools are excluded. Default retries must write and compile a
report draft before further exploration, with missing checks clearly identified.
If the default local-provider investigation exhausts its retries, a separate
tool-free request produces `report/partial-report.pdf` from bounded evidence
excerpts. It is explicitly marked incomplete, retains its evidence packet, and
never overwrites `report.pdf` or changes the failed investigation's exit status.
This fallback is not used for custom missions or user-supplied omo configurations.
Set `CORUSCANT_PROGRESS_TIMEOUT` inside the guest to change this interval in
seconds (0 disables it). Custom missions disable this check by default.
Operator interrupts stop the run without triggering another attempt.
Large tool responses are abbreviated to 12,000 characters in the model context;
the complete response remains in `analysis/tool-output/` for targeted queries.
Generated local-provider settings disable omo's codemode extension: shell and
file tools are directly callable, avoiding JavaScript wrapper errors and loops.
The generated local configuration runs a sequential analyst with shell and file
tools (`bash`, `read`, `write`, `edit`, `grep`, `find`, `ls`), without delegation.
User-provided omo configurations retain their own tool selection.
The working context is capped at 49,152 tokens, with 8,192 reserved for output
and 4,096 recent tokens retained during compaction. This brings summarization
forward to about 40k tokens; raw forensic outputs remain on disk.
User-supplied omo configurations retain their tool settings.
When `/health` identifies Strata, the generated provider explicitly disables
thinking (`reasoning_effort: none`): thinking-only compaction replies can contain
no answer text, causing omo to abort. User-supplied providers are left unchanged.

```bash
nix run --impure .#forensic -- --model=qwen3.8:27b dfir-autonomous
nix run --impure .#forensic -- --model qwen3.8:27b   # interactive: dfir-autonomous inside uses it too
# model server behind a key: CORUSCANT_API_KEY keeps it out of shell history / ps
CORUSCANT_API_KEY=sk-... nix run --impure .#forensic -- --model=my-model dfir-autonomous
nix run --impure .#forensic -- --api-key=sk-... --model=my-model dfir-autonomous
# model server (or gateway) on another host port
nix run --impure .#forensic -- --host-port=8080 --model=my-model dfir-autonomous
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

