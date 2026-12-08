# Building and using a DFIR collection kit

This is the acquisition side of the `forensic` host. Coruscant **analyses**
evidence (`/shared` → toolset → typst report); this procedure explains how to
**collect** that evidence on a suspected-compromised Windows, Linux, macOS or
mobile target so it can be dropped into a case directory and analysed.

No collection binaries are shipped in this repository, on purpose:

- most of these tools have licences that forbid redistribution (KAPE, DumpIt)
  or that you should accept yourself (Sysinternals, Magnet EULA);
- a binary in a git repo cannot be audited, goes stale, and is exactly what
  an AV/EDR on the target will flag if it was tampered with;
- a responder must be able to prove where every executable came from:
  download it from the upstream release, verify it, record its hash.

So the kit is **rebuilt by each responder** from upstream sources, following
the per-platform pages below.

| Platform | Page | Fast triage | Memory |
|---|---|---|---|
| Windows | [collect/windows.md](collect/windows.md) | KAPE, DFIR-ORC, FastIR Artifacts | WinPmem, DumpIt |
| Linux | [collect/linux.md](collect/linux.md) | UAC | AVML (LiME, Linpmem as alternatives) |
| macOS | [collect/macos.md](collect/macos.md) | UAC, `log collect`, `sysdiagnose` | not practical on modern Macs |
| Mobile | [collect/mobile.md](collect/mobile.md) | iOS backup / AndroidQF, MVT | n/a |

The versions the reference kit was validated with, and the SHA-256 of each
binary, are in [collect/kit-manifest.md](collect/kit-manifest.md).

---

## 1. Kit layout

One removable drive (USB 3, ≥ 64 GB, exFAT so Windows, Linux and macOS can all
read and write it). Keep tools and outputs on **separate partitions or
separate drives** when you can: the tools partition can then be made
read-only, and a full output disk cannot corrupt the toolkit.

```
KIT/
├── README.md                  ← a printed copy of these pages (no network on site)
├── HASHES.sha256              ← sha256 of every file in the kit, generated at build time
├── Windows/
│   ├── QUICKWIN.md            ← the 4 commands you need in a hurry
│   ├── FastCollect/
│   │   ├── kape/              ← kape.exe, gkape.exe, Targets\, Modules\ (+ Modules\bin\ EZ Tools)
│   │   ├── Fastir/
│   │   │   ├── FastIR-Artifacts-Windows-x64/fastir_artifacts/
│   │   │   └── FastIR-Artifacts-Windows-x86/fastir_artifacts/
│   │   └── Orc.exe            ← DFIR-ORC capsule built with your own configuration
│   ├── tools/                 ← 7za.exe (7-Zip Extra) for encrypted archives
│   └── RamDump/
│       ├── winpmem/           ← winpmem_mini_x64_rc2.exe, winpmem_mini_x86.exe, go-winpmem_amd64_*_signed.exe
│       └── DumpIt_ForWindows/ ← x64\, x86\, ARM64\ (DumpIt.exe + converters)
├── Linux/
│   ├── FastCollect/uac-<ver>/ ← UAC (also covers macOS, BSD, ESXi, AIX, Solaris)
│   └── RamDump/AVML/          ← avml, avml-minimal, avml-aarch64, avml-armv6b, ...
├── Android/                   ← AndroidQF builds (linux/windows/darwin), adb platform-tools
├── iOS/                       ← libimobiledevice / iTunes notes
└── OUT/                       ← (separate partition) collection outputs
```

## 2. Building the kit

1. Download every tool **from its upstream release page only** (links in each
   platform page and in the manifest). No mirrors, no "all-in-one" packs.
2. Verify what can be verified: release checksums/signatures when published,
   Authenticode on Windows binaries (`Get-AuthenticodeSignature .\x.exe`), and
   compare with the manifest when you use the same version.
3. Configure the tools that need it (DFIR-ORC capsule, FastIR `.ini`, KAPE
   `--sync`), then test the whole kit on a **lab VM** of each OS. A collection
   tool you run for the first time during an incident is a liability.
4. Generate the kit manifest and store a copy outside the kit:

   ```bash
   cd /media/KIT && find . -type f ! -name HASHES.sha256 -print0 | sort -z | xargs -0 sha256sum > HASHES.sha256
   ```

5. Before each engagement, re-check it (`sha256sum -c HASHES.sha256`) and
   update the tools (`kape.exe --sync`, new UAC/AVML releases). Re-run step 3
   after any update.
6. Expect AV/EDR detections: memory acquisition drivers and DFIR-ORC are
   legitimately flagged by some products. Coordinate with the client's
   security team (allow-list by hash, not by path) rather than disabling
   protections yourself.

## 3. Rules on site

These apply to every platform.

1. **Document before touching**: date/time and the target's clock skew vs a
   reference clock, hostname, logged-on user, who you are, who authorised the
   collection, the exact state of the machine (on, locked, network connected).
2. **Order of volatility** (RFC 3227): memory → network state → processes →
   disk artifacts → backups. If the host is believed compromised and is
   powered on, **capture RAM first**; never reboot or power off "to be safe".
3. **Do not write to the evidence disk.** Outputs go to the kit's OUT
   partition, a second external disk or a network share. Run the tools from
   the kit, not from a copy on `C:\` or `/tmp` (when an EDR push leaves no
   other choice, write it down: it becomes part of the evidence story).
4. **Isolate, don't unplug**: prefer EDR network containment or a
   switch-port/VLAN isolation that keeps the host alive; pulling the cable
   loses the network state you are about to collect.
5. **Log every action**: a plain text notes file on the kit, one line per
   command with UTC timestamp and the exact command line. Keep the tools' own
   logs (KAPE `*_ConsoleLog.txt`, ORC `*_Outcome.json`, UAC `uac.log`).
6. **Hash and seal**: SHA-256 every archive as soon as it is written, record
   the hashes in the notes and in the chain-of-custody form, then encrypt for
   transport (`7z a -p -mhe=on`, or the tool's own encryption). Never send the
   password through the same channel as the archive.
7. **Accept the footprint**: running anything on a live system changes it
   (prefetch, amcache, shimcache, bash history, loaded drivers...). Note which
   tools you ran and when, so an analyst can tell your traces from the
   attacker's.

## 4. Handing the collection to Coruscant

Copy (never move) the sealed archives into a case directory, verify the hashes
again, extract, and launch the forensic VM on it:

```bash
mkdir -p ~/cases/CASE-001/artifacts && cd ~/cases/CASE-001
cp /media/KIT/OUT/HOST_* artifacts/ && sha256sum artifacts/*        # compare with the custody form
nix run --impure github:Yunor743/coruscant#forensic -- dfir-autonomous
# or interactively, with the analyst in the loop:
nix run --impure github:Yunor743/coruscant#forensic
```

Leave a short `README.md` in the case directory (what was collected, from which
host, with which tool, the operator's questions): the autonomous analyst reads
it first (skill `dfir-workflow`, phase 1).

What each collection becomes inside the VM:

| Collected | Analysed with (in the VM) |
|---|---|
| KAPE / FastIR / ORC tree: `$MFT`, hives, `.evtx`, prefetch, amcache | `mftecmd`, `recmd`, `regripper`, `evtxecmd`, `hayabusa`, `chainsaw`, `pecmd`, `amcacheparser`, `log2timeline` (skill `windows-forensics`) |
| DFIR-ORC `.7z` archives | `7z x` (p7zip is installed), then as above; `NTFSInfo` / `USNInfo` CSVs are already parsed |
| UAC `.tar.gz` (Linux/macOS live response + files + bodyfile) | skill `linux-macos-forensics`, `target-query`, `log2timeline` |
| RAM: `.raw`, `.dmp`, `.lime` | `vol` (Volatility 3, skill `memory-forensics`) |
| iOS backup / Android AndroidQF or `adb` dump | `ileapp`, `aleapp`, `rleapp`, `mobsf` (skill `mobile-forensics`); MVT via `nix shell nixpkgs#mvt` |

## 5. References

- RFC 3227, *Guidelines for Evidence Collection and Archiving*: https://www.rfc-editor.org/rfc/rfc3227
- ForensicArtifacts (artifact definitions used by FastIR, GRR, plaso): https://github.com/ForensicArtifacts/artifacts
- SANS posters (Windows forensic analysis, Eric Zimmerman's tools): https://www.sans.org/posters/
- ANSSI DFIR-ORC: https://dfir-orc.github.io
