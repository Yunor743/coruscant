# Linux collection

Live triage of a suspected-compromised Linux host (servers, workstations,
containers hosts, ESXi). Read [../COLLECT.md](../COLLECT.md) first.

In the examples the kit is mounted at `/mnt/kit` and the output drive at
`/mnt/out`. Everything runs as **root**.

```bash
OUT=/mnt/out/$(hostname)_$(date -u +%Y%m%dT%H%M%SZ); mkdir -p "$OUT"
date -u; uname -a; cat /proc/version     # write these in your notes before anything else
```

Practical traps:

- USB drives are often auto-mounted `noexec`: run scripts with `sh ./uac`, or
  `mount -o remount,exec /mnt/kit`. As a last resort copy the binaries to
  `/dev/shm` (RAM, not the evidence disk) and write that down.
- Never run from or write to the target's `/tmp` or `/root`.
- On a remote server without physical access, collect to an NFS/SSHFS mount
  or stream (AVML `--url`, UAC transfer options) rather than to local disk.

## Quick win

```bash
cd /mnt/kit/Linux
# 1. memory
./RamDump/AVML/avml acquire "$OUT/memory.lime"
# 2. artifacts (live response + logs + persistence + bodyfile)
cd FastCollect/uac-*/ && ./uac -p ir_triage "$OUT"
# 3. seal
sha256sum "$OUT"/* | tee "$OUT.sha256"
```

---

## UAC (Unix-like Artifacts Collector)

- Releases: https://github.com/tclahr/uac/releases
- Documentation: https://tclahr.github.io/uac-docs/
- Licence: Apache-2.0
- Reference kit: UAC **3.4.0** (442 artifact definitions; ships `avml`
  0.20.0 in `bin/linux/x86_64/`, `statx` for every Linux architecture, `zip`
  for ESXi, `statf`/`zip` for FreeBSD/NetScaler).

UAC is a POSIX shell script with no dependencies: the same folder works on
Linux, macOS, FreeBSD, NetBSD, OpenBSD, ESXi, AIX, Solaris and NetScaler.

### Profiles

| Profile | Use |
|---|---|
| `ir_triage` | default for a live host: live response (processes, network, users, mounts...), logs, persistence, shell histories, SSH, packages, bodyfile, executables hashes |
| `full` | `ir_triage` plus far more files (browsers, applications, larger logs) |
| `offline` | against a mounted image (`-m MOUNT_POINT`), no live response |
| `offline_ir_triage` | the triage subset for a mounted image |

Since 3.4.0 the `files/applications/ai_tools/*` artifacts collect sessions,
configuration **and credentials** of AI coding assistants (Claude Code,
Codex, Copilot, Cursor, Gemini...). `ir_triage` and `offline_ir_triage`
exclude them; treat `full` / `offline` outputs as containing secrets.

### Run

```bash
cd /mnt/kit/Linux/FastCollect/uac-3.4.0

./uac -p ir_triage "$OUT"                                       # live triage
./uac -p ir_triage -H "$OUT"                                    # + hash every collected file
./uac -p full -a ./artifacts/memory_dump/avml.yaml "$OUT"       # memory + full collection
./uac -p ir_triage -a \!artifacts/bodyfile/bodyfile.yaml "$OUT" # exclude one artifact (bodyfile is slow on big disks)
./uac -p ir_triage -a /mnt/kit/custom_artifacts/\* "$OUT"       # add your own artifacts
./uac -p offline -m /mnt/evidence_root -s linux "$OUT"          # mounted image of another system
./uac -p ir_triage -f zip -P 'infected' "$OUT"                  # encrypted zip output
```

| Option | Effect |
|---|---|
| `-p PROFILE` / `-a ARTIFACT` | what to collect (combinable, `!` excludes) |
| `-o BASENAME` | output name (default `uac-<hostname>-<os>-<timestamp>`) |
| `-f FORMAT` / `-P PASSWORD` | output format `tar` (tar.gz when gzip exists, default), `zip` or `none` / zip password (legacy ZipCrypto through `zip`: re-encrypt with 7z AES for transport) |
| `-m MOUNT_POINT` / `-s OS` | offline collection of a mounted image |
| `-D VAR=VALUE` | artifact variables (e.g. `-D avml_max_memory=...`) |
| `-H` | hash collected files |
| `-u` | run as non-root (degraded, only when root is impossible) |
| `--temp-dir PATH` | working dir (put it on the output drive) |
| `-c FILE` | alternative config |

`config/uac.conf` defaults worth knowing: network and pseudo file systems are
not walked (`9p, afs, autofs, cifs, davfs, fuse, kernfs, nfs, nfs4,
rpc_pipefs, smbfs, sysfs`), hashes are `md5, sha1`, mtime/ctime are used for
`find` filters. Output: one archive plus `uac.log` and an acquisition log
with the archive hash.

---

## Memory

### AVML (Microsoft)

- Releases: https://github.com/microsoft/avml/releases
- Licence: MIT
- Reference kit: AVML **0.20.0**: `avml` (x86_64), `avml-aarch64`,
  `avml-armv6b`, `avml-minimal*` (no upload support, smaller), `avml.exe`
  (Windows build of the conversion tool).

Static binary, no kernel module: reads `/proc/kcore`, then `/dev/crash`, then
`/dev/mem` (first that works). Output is LiME format.

```bash
./avml acquire "$OUT/memory.lime"                    # raw LiME
./avml acquire --compress "$OUT/memory.lime"         # snappy-compressed (smaller, convert before analysis)
./avml acquire --url "https://upload.example/presigned" --delete "$OUT/memory.lime"   # HTTP PUT then delete local copy
./avml convert --help                                # compressed LiME <-> LiME <-> raw
```

Through UAC: `./uac -a ./artifacts/memory_dump/avml.yaml -p ir_triage "$OUT"`
(the artifact also grabs `vmlinu*` and `System.map*` for symbol building, and
skips hosts with more RAM than `avml_max_memory`).

When it fails: kernel lockdown (Secure Boot in integrity/confidentiality
mode) or a hardened kernel without `/proc/kcore` blocks AVML. Then:

| Tool | Notes |
|---|---|
| LiME https://github.com/504ensicsLabs/LiME (original author: https://github.com/jtsylve/LiME) | kernel module, must be compiled for the **exact** target kernel (prepare one per kernel of your fleet in advance; never compile on the target) |
| Linpmem https://github.com/Velocidex/Linpmem | Velocidex kernel driver, same constraint |
| dumpit-linux https://github.com/MagnetForensics/dumpit-linux | Magnet, eBPF/`/proc/kcore` based |
| `dd if=/proc/kcore` | ELF core of the kernel's view of memory; avml does this better |
| `dd if=/dev/mem` | limited to the first MB on kernels with `STRICT_DEVMEM` (all modern distributions): almost useless |

### Make the dump analysable

Volatility 3 needs a symbol table (ISF) that matches the target kernel
**exactly**. Record and collect:

- `uname -a`, `/proc/version`, `/etc/os-release`;
- `/boot/System.map-$(uname -r)` and `/boot/vmlinuz-$(uname -r)` (UAC does it);
- the name and version of the distribution's kernel debug package
  (`linux-image-$(uname -r)-dbg`, `kernel-debuginfo-...`).

The ISF is then built offline with `dwarf2json` from the debug `vmlinux`;
see skill `memory-forensics` in the forensic VM.

## References

- UAC: https://github.com/tclahr/uac
- AVML: https://github.com/microsoft/avml
- LiME: https://github.com/504ensicsLabs/LiME
- Linpmem: https://github.com/Velocidex/Linpmem
- dumpit-linux: https://github.com/MagnetForensics/dumpit-linux
- dwarf2json: https://github.com/volatilityfoundation/dwarf2json
