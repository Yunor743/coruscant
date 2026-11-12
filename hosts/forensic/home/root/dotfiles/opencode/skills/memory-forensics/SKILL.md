---
name: memory-forensics
description: Volatility 3 workflows over RAM dumps for windows, linux and mac. Process listing, injection detection, network artifacts, credential material. Use when the case contains a memory dump.
---

# Memory forensics

## Start

```bash
vol -f /shared/artifacts/mem.raw windows.info
vol -f /shared/artifacts/mem.raw windows.pslist
vol -f /shared/artifacts/mem.raw windows.pstree
```

If windows.info fails with "no suitable layer", the dump may be linux or mac: try linux.info, linux.pslist, mac.pslist. Report the OS and build you identified. A wrong symbol table produces silently wrong output, so confirm the build string looks sane.

## Core windows plugin set

- windows.cmdline: full command lines per process, first pass for anything odd
- windows.netscan: sockets and connections with owning process, correlate with the pcap
- windows.malfind: RWX injection candidates. Every hit is a lead, not a finding
- windows.dlllist --pid N: loaded modules, look for unsigned modules in system processes
- windows.handles --pid N: mutexes, files, pipes
- windows.registry.hivelist and windows.registry.printkey: Run keys from memory, useful when disk registry was cleaned
- windows.filescan, then windows.dumpfiles --virtaddr: recover files from memory, including deleted
- windows.memmap --pid N --dump: full process memory of a suspect process

```bash
vol -f /shared/artifacts/mem.raw windows.malfind
vol -f /shared/artifacts/mem.raw windows.dumpfiles --virtaddr 0xADDR
capa /shared/analysis/vol/dump.bin
```

## Cross-checks (mandatory before calling anything a finding)

- malfind hit: confirm the same pid looks odd in pslist/cmdline (wrong parent, misspelled system binary, path outside system dirs) and cross-check the dump with yara.
- netscan entries: match against zeek or tshark over the same period.
- Process with a system-like name: compare image path in pslist vs cmdline and dlllist.

## Credentials

windows.hashdump and windows.lsadump extract NTLM hashes from memory. Run them only when the operator explicitly asked for credential material. Never write hashes into the report; reference the output file and note that the material is sensitive.

## Linux/mac memory

linux.pslist, linux.bash (in-memory bash history), linux.sockstat, linux.tty-input, linux.check_syscall for hooking. Same cross-check discipline.

## Output discipline

Every plugin run writes to /shared/analysis/vol/<plugin>.txt plus a one-line note of what you looked for. Volatility on a wrong profile does not always error loudly; empty or absurd pslist output is the signal.
