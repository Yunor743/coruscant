# Windows collection

Live triage of a suspected-compromised Windows host. Read
[../COLLECT.md](../COLLECT.md) first (on-site rules, kit layout, chain of
custody).

In the examples the kit is `D:\` and the output drive is `E:\`. Open an
**elevated** PowerShell, `cd D:\Windows`, and set the output folder once:

```powershell
$OUT = "E:\out\$env:COMPUTERNAME`_$((Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ'))"
New-Item -ItemType Directory -Force $OUT | Out-Null
```

## Quick win

The minimum when time is short, in this order:

```powershell
# 1. Memory (before anything else touches the system)
.\RamDump\winpmem\winpmem_mini_x64_rc2.exe "$OUT\memory.raw"
#    or: .\RamDump\DumpIt_ForWindows\x64\DumpIt.exe /T RAW /O "$OUT\memory.raw" /Q /N

# 2. Artifacts
.\FastCollect\kape\kape.exe --tsource C: --tdest "$OUT\kape" --target KapeTriage --vss
#    or, with your own DFIR-ORC capsule (see below):
.\FastCollect\Orc.exe /out="$OUT\orc"

# 3. Seal
Get-ChildItem -Recurse -File $OUT | Get-FileHash -Algorithm SHA256 | Export-Csv "$OUT\..\$(Split-Path $OUT -Leaf).sha256.csv" -NoTypeInformation
```

## Which tool

| | KAPE | DFIR-ORC | FastIR Artifacts |
|---|---|---|---|
| Author | Eric Zimmerman / Kroll | ANSSI | OWN / Sekoia |
| Licence | free, **no redistribution**, paid licence for commercial/client work | LGPL-2.1 | LGPL-3.0 |
| Speed | very fast (targeted copy) | slower (exhaustive) | fast |
| Parses on site | yes (modules) | no (raw + NTFS/USN metadata CSVs) | no |
| Volume | targeted | large | targeted |
| Scale | 1 to a few hosts | whole fleet (GPO, SCCM, EDR) | 1 host |
| Memory | via modules (WinPmem, DumpIt) | pagefile in default config, RAM optional | no |
| Customisation | `.tkape` / `.mkape` YAML | embedded XML config | ForensicArtifacts YAML |
| Needs config before use | no | **yes** (build your capsule) | no |

Rule of thumb:

- one host, you want a timeline fast → **KAPE**;
- one host, open-source only → **FastIR Artifacts**;
- many hosts, one standard collection that is identical everywhere → **DFIR-ORC**;
- through an EDR live-response session → KAPE or FastIR (small); ORC works but is heavier.

---

## KAPE

- Download (registration form, licence terms): https://www.kroll.com/kape
- Documentation: https://ericzimmerman.github.io/KapeDocs/
- Targets and modules: https://github.com/EricZimmerman/KapeFiles
- Reference kit: KAPE 1.3.0.2 (267 targets, 288 modules after `--sync`).

### Build

```powershell
cd D:\Windows\FastCollect\kape
.\kape.exe --sync                 # pull the latest Targets/Modules from KapeFiles
.\Get-KAPEUpdate.ps1              # update kape.exe itself
```

`Modules\bin\` must hold the executables the modules call. The reference kit
has the EZ Tools there (AmcacheParser, AppCompatCacheParser, bstrings,
EvtxECmd, JLECmd, LECmd, MFTECmd, PECmd, RBCmd, RecentFileCacheParser, RECmd,
SBECmd, SQLECmd, SrumECmd, SumECmd, WxTCmd). Get them with
`Get-ZimmermanTools.ps1` (https://ericzimmerman.github.io/) or the `!!ToolSync`
module. For memory modules, copy the binary under the name the module expects:
`Velocidex_WinPmem.mkape` calls `winpmem.exe`, `DumpIt_Memory.mkape` calls
`DumpIt.exe`.

7-Zip is **not** part of KAPE: add the standalone `7za.exe` (7-Zip Extra,
https://www.7-zip.org/download.html) to the kit if you want to encrypt on site.

### Collect (targets)

```powershell
cd D:\Windows\FastCollect\kape

# list targets (use an absolute path if the relative one is not found)
.\kape.exe --tlist D:\Windows\FastCollect\kape\Targets
.\kape.exe --tlist D:\Windows\FastCollect\kape\Targets --tdetail

# standard triage, including Volume Shadow Copies
.\kape.exe --tsource C: --tdest "$OUT\kape" --target KapeTriage --vss

# several targets at once
.\kape.exe --tsource C: --tdest "$OUT\kape" --target KapeTriage,MemoryFiles,USBDevicesLogs

# into a single container (base name required) instead of a folder tree
.\kape.exe --tsource C: --tdest "$OUT\kape" --target KapeTriage --vhdx $env:COMPUTERNAME
```

Useful targets (names as shipped in KapeFiles):

| Target | Content |
|---|---|
| `KapeTriage` | compound: Antivirus, EventLogs, EvidenceOfExecution, FileSystem (`$MFT`, `$LogFile`, `$J`...), LNKFilesAndJumpLists, PowerShellConsole, RecycleBin_InfoFiles, RegistryHives, RemoteAdmin, ScheduledTasks, SRUM, SUM, WebBrowsers, WindowsTimeline |
| `!SANS_Triage` | larger compound used in SANS classes |
| `!BasicCollection` | minimal compound |
| `RegistryHives` | SAM, SYSTEM, SOFTWARE, SECURITY, NTUSER.DAT, UsrClass.dat + transaction logs |
| `EventLogs`, `EventLogs-RDP` | `.evtx` |
| `$MFT`, `FileSystem` | NTFS metadata |
| `Amcache`, `Prefetch`, `EvidenceOfExecution` | execution artifacts |
| `WebBrowsers` (or `Chrome`, `EdgeChromium`, `Firefox`...) | browser history |
| `ScheduledTasks`, `StartupFolders`, `StartupInfo`, `WBEM` | persistence (WBEM = WMI repository) |
| `BITS` | BITS jobs database |
| `USBDevicesLogs`, `USBDetective` | USB history |
| `PowerShellConsole` | `ConsoleHost_history.txt` |
| `MemoryFiles` | `pagefile.sys`, `hiberfil.sys`, `swapfile.sys` |
| `Antivirus`, `WindowsDefender` | AV logs and quarantine |
| `CloudStorage_Metadata`, `MicrosoftTeams` | cloud sync and Teams |

### Parse (modules)

Parsing is optional on site: the forensic VM has the same EZ Tools. When you
want results immediately:

```powershell
.\kape.exe --tsource C: --tdest "$OUT\kape" --target KapeTriage `
           --mdest "$OUT\parsed" --module !EZParser
```

| Module | Does |
|---|---|
| `!EZParser` | compound: every EZ Tool on the collected tree (CSV) |
| `MFTECmd`, `EvtxECmd`, `PECmd`, `AmcacheParser` | one parser each |
| `RECmd_AllBatchFiles` | registry with every RECmd batch file |
| `Hayabusa`, `Chainsaw` | Sigma-based event log triage (binaries in `Modules\bin`) |
| `Velocidex_WinPmem`, `DumpIt_Memory`, `MagnetForensics_RAMCapture` | memory acquisition (binary in `Modules\bin`) |

### GUI, batch and remote use

- `gkape.exe`: pick targets/modules, it shows the equivalent command line.
  Always point the destination to another disk than the source.
- `_kape.cli` next to `kape.exe`: one command line per line (without
  `kape.exe`); running `kape.exe` with no arguments executes them all. Useful
  for a fixed runbook or a network share:
  `--tsource C: --tdest \\server\dfir$\%COMPUTERNAME% --target KapeTriage`
- EDR live response (RTR, Defender Live Response...): push the `kape` folder,
  write to a local temp dir, then download the container:
  `.\kape.exe --tsource C: --tdest C:\Windows\Temp\kape --target KapeTriage --zip $env:COMPUTERNAME`
- KAPE can also push results to SFTP, S3 or an Azure SAS URL; see
  `kape.exe --help` for the exact switches of your version.

---

## DFIR-ORC

- Releases: https://github.com/DFIR-ORC/dfir-orc/releases
- Default configuration repository: https://github.com/DFIR-ORC/dfir-orc-config
- Documentation: https://dfir-orc.github.io
- Walkthrough to configure your own capsule: https://gist.github.com/Yunor743/47e152fbb07c8444389d5f68a06e24c9
- Reference kit: `Orc.exe` = DFIR-ORC **v10.4.0** capsule (`v10.4.0-x64-xp`,
  32-bit launcher that also runs on legacy Windows and starts the right
  architecture), built from `dfir-orc-config`, requires Administrator.

DFIR-ORC is useless without a configuration: the release binaries are
`DFIR-Orc_x86.exe` / `DFIR-Orc_x64.exe`, and you **embed** the configuration
and third-party tools into one capsule.

Main components, all inside the one binary (`Orc.exe <Tool> /?` for help):

| Component | Role |
|---|---|
| `WolfLauncher` | default entry point: runs the archives/commands of the embedded config |
| `GetThis` | file collection by path, name, size, header, ADS, YARA, from live volume and VSS (resurrects deleted resident files) |
| `NTFSInfo` / `USNInfo` / `FatInfo` | MFT and USN journal enumeration to CSV (timestamps, hashes, Authenticode) |
| `NTFSUtil`, `GetSectors` | volume/VSS listing, boot code and raw sectors |
| `FastFind` | IOC search (names, hashes, registry, YARA) over NTFS and VSS |
| `RegInfo`, `ObjInfo`, `GetSamples` | registry values, kernel object directory, autostart binaries |
| `ToolEmbed` | builds the capsule (used by the `configure` script) |

### Build the capsule

1. Clone `dfir-orc-config`.
2. Put `DFIR-Orc_x86.exe` and `DFIR-Orc_x64.exe` from the release into its
   `tools\` folder, along with the third-party tools the configuration
   references from `7z:#Tools`. Download them yourself, it is their licence:
   Sysinternals `autorunsc.exe`, `handle.exe`, `Tcpvcon.exe`, `Listdlls.exe`
   (https://learn.microsoft.com/sysinternals/) and `PersistenceSniper.psm1`
   (https://github.com/last-byte/PersistenceSniper).
3. Adjust `config\DFIR-ORC_config.xml` (WolfLauncher: archives and commands)
   and the per-command XML files (`GetThis_*.xml`, `NTFSInfo_*.xml`...).
4. Run the repository's `configure` script; the capsule lands in `output\`.
   Rename it `Orc.exe` and test it on a lab VM.

### What the reference configuration collects

Output: one `ORC_<SystemType>_<FullComputerName>_<Archive>.7z` per archive,
plus `*_Outline.json` (what was planned), `*_Outcome.json` (what happened)
and a `.log`. Archives marked optional only run when requested.

| Archive (`keyword`) | Optional | Content |
|---|---|---|
| `ORC_General` | no | VSS list, `USNInfo`, `NTFSInfo` (live + shadows, hashes + Authenticode for PE), `FatInfo`, `GetThis` (default, additional, protected sets), browser history from every Chromium/Firefox/IE/Edge/Brave/Safari profile, resident files, `SystemInfo`, `autorunsc`, boot code (`GetSectors`), `handle`, `ObjInfo`, `route`, DNS cache, `Tcpvcon`, `netstat -ano`, `GetSamples` (autoruns-referenced binaries), `Listdlls`, BITS jobs, ARP cache, PowerShell: PersistenceSniper, WMI event consumers, .NET assembly ETW trace (5 s), `Get-Process`/`win32_process`, DNS zones and AD computers on servers/DCs, Azure/AWS instance metadata |
| `ORC_Memory` | yes | `pagefile.sys` (only if ≥ 4 GB free); the DumpIt RAM command exists but is commented out |
| `ORC_FastFind` | yes | IOC search with `FastFind_config.xml` (VSS oldest/mid/newest) |
| `ORC_Offline` | yes | same collection run against an offline image |
| `ORC_Debug` | yes | raw `$MFT` |

Optional commands inside `ORC_General`: `GetYara` (needs your rules),
`GetFuzzyHash` (ssdeep of user/temp/recycle-bin files), `GetCatroot`,
`GetSDS` (`$Secure:$SDS`), `GetMemoryDmp` (`MEMORY.DMP`), `GetExtAttrs`,
`GetThis_Optional`, `GetBrowsers_Artefacts`, `NTFSInfoNoLimit`.

> `Azure_Identity` asks the instance metadata service for a **managed
> identity OAuth token**. On an Azure VM the archive then contains a live
> credential: treat ORC outputs as secrets, or remove that command.

### Run

```powershell
cd D:\Windows\FastCollect
.\Orc.exe /out="$OUT\orc"                         # default (non-optional) archives
.\Orc.exe /+key=ORC_Memory /out="$OUT\orc"        # also an optional archive
.\Orc.exe /key=ORC_FastFind /out="$OUT\orc"       # only this archive
```

Check the WolfLauncher options of your version in the documentation
(`/key`, `/+key`, `/-key`, `/out`, `/temp`, `/offline`, `/computer`...).
Outputs can be encrypted to a recipient certificate and uploaded (SMB/BITS),
both configured in the XML.

Fleet deployment: same capsule pushed by GPO scheduled task, SCCM/Intune or
EDR, `/out` pointing to a write-only share.

---

## FastIR Artifacts

- Releases: https://github.com/OWNsecurity/fastir_artifacts/releases
- Reference kit: Windows x64 and x86 builds (PyInstaller folders, keep the
  whole `fastir_artifacts\` directory).

The kit's `fastir_artifacts.ini` (same for x64 and x86):

```ini
include = Essentials
sha256 = True
```

Every command-line option can live in that file; a fuller example:

```ini
include = Essentials
exclude = BrowserCache,WindowsSearchDatabase
directory = custom_artifacts
library = True
output = E:\out\fastir
maxsize = 10000000
sha256 = True
```

`Essentials` is defined in `share\artifacts\own.yaml` as the union of
`WindowsEssentials`, `LinuxEssentials` and `DarwinEssentials`. On Windows that
is: registry hives and their transaction logs, Amcache, prefetch, recent files,
jump lists, `ActivitiesCache.db`, `RecentFileCache.bcf`, SRUM, shim databases,
WMI repository (CIM), GPO scripts, scheduled tasks, startup folders,
`setupapi` logs, all `.evtx`, `$MFT`, `$LogFile`, BITS database, hosts file,
`system.ini`, Chrome/Firefox/IE/Opera/Safari history, firewall rules, and a
set of WMI queries (users, AV product, DNS cache, drivers, hotfixes, installed
software, sessions, network connections, processes, services, startup
commands...).

```powershell
cd D:\Windows\FastCollect\Fastir\FastIR-Artifacts-Windows-x64\fastir_artifacts
.\fastir_artifacts.exe -o "$OUT\fastir"                     # uses the .ini (Essentials + sha256)
.\fastir_artifacts.exe -i WindowsEventLogs,WindowsPrefetch -o "$OUT\fastir"
.\fastir_artifacts.exe -e BrowserCache,WindowsSearchDatabase -m 10000000 -o "$OUT\fastir"
```

| Option | Effect |
|---|---|
| `-o DIR` | output directory |
| `-i LIST` / `-e LIST` | artifacts to include / exclude |
| `-d DIR` | extra YAML artifact definitions |
| `-l` | also load the ForensicArtifacts library |
| `-m BYTES` | skip files larger than this |
| `-s` | SHA-256 of every collected file |

Output: a tree mirroring the source, plus JSONL logs (ECS fields) with PE
metadata (imphash, compile time, signer, version info). Use the x86 build on
32-bit systems.

Custom definition example (FILE_INFO = metadata only, no copy):

```yaml
name: System32Metadata
doc: Metadata about dll and exe files in System32.
sources:
- type: FILE_INFO
  attributes:
    paths:
    - '%%environ_systemroot%%\System32\*.dll'
    - '%%environ_systemroot%%\System32\**\*.dll'
    separator: '\'
supported_os: [Windows]
```

---

## Memory

Capture RAM **first**, to the external drive, and note the exact start/end
time. Expect roughly the size of physical RAM on disk.

### WinPmem

- Releases: https://github.com/Velocidex/WinPmem/releases
- Reference kit: `winpmem_mini_x64_rc2.exe`, `winpmem_mini_x86.exe`
  (driver 2.0.1), `go-winpmem_amd64_1.0-rc1_signed.exe`,
  `go-winpmem_amd64_1.0-rc2_signed.exe`.

```powershell
.\RamDump\winpmem\winpmem_mini_x64_rc2.exe "$OUT\memory.raw"        # raw image
.\RamDump\winpmem\winpmem_mini_x64_rc2.exe -u                        # unload the driver if a previous run left it
.\RamDump\winpmem\go-winpmem_amd64_1.0-rc2_signed.exe acquire "$OUT\memory.raw"
```

Keep both generations: when one driver is refused (HVCI, EDR, old OS), the
other may load.

### DumpIt (Magnet Forensics, ex-Comae)

- Download: Magnet Forensics free tools (Magnet DumpIt for Windows),
  https://www.magnetforensics.com/free-tools/ ; Magnet EULA, no redistribution.
- Reference kit: DumpIt 3.1.0.0 (`x64`, `x86`, `ARM64`).

```powershell
.\RamDump\DumpIt_ForWindows\x64\DumpIt.exe /T RAW /O "$OUT\memory.raw" /Q /N
.\RamDump\DumpIt_ForWindows\x64\DumpIt.exe /O "$OUT\memory.dmp" /Q /N /U   # crash-dump format, uncompressed
```

| Switch | Effect |
|---|---|
| `/T RAW` or `/T DMP` | output type (default DMP, readable by WinDbg and Volatility) |
| `/O FILE` | output file |
| `/Q` | no questions |
| `/N` | **no analytics** sent to Comae/Magnet (always use it) |
| `/U` / `/R` | do not compress / compress (compression is automatic above 32 GB) |
| `/J` | no JSON metadata file |

Converters shipped with DumpIt: `Z2Dmp` (compressed dump to `.dmp`, needed
before Volatility), `Hibr2Bin` / `Hibr2Dmp` (`hiberfil.sys` to raw/dmp),
`Dmp2Bin`, `Bin2Dmp`, `Dmp2Json`.

Do **not** use `ComaeRespond.ps1` / `Comae.psm1` from the DumpIt package: they
download a toolkit and upload the dump to a Comae cloud tenant.

### Also collect

`pagefile.sys`, `hiberfil.sys`, `swapfile.sys` (KAPE `MemoryFiles`, ORC
`ORC_Memory`), and `C:\Windows\MEMORY.DMP` if a crash dump exists.

---

## After the collection

```powershell
# hash everything
Get-ChildItem -Recurse -File E:\out | Get-FileHash -Algorithm SHA256 | Export-Csv E:\out\hashes.csv -NoTypeInformation

# encrypted archive (headers encrypted too), password asked interactively
D:\Windows\tools\7za.exe a -p -mhe=on "E:\out\$env:COMPUTERNAME`_evidence.7z" $OUT
Get-FileHash "E:\out\$env:COMPUTERNAME`_evidence.7z" -Algorithm SHA256

# transfer
robocopy E:\out \\server\dfir$\CASE-001\$env:COMPUTERNAME /E /MT:16 /R:1 /W:1
```

Before leaving: record the clock skew, keep the tools' logs
(`*_ConsoleLog.txt`, `*_CopyLog.csv`, ORC outline/outcome, FastIR JSONL),
write down every file your tools created on the target, unload memory
drivers, and fill the custody form.

## References

- KAPE docs: https://ericzimmerman.github.io/KapeDocs/
- KapeFiles: https://github.com/EricZimmerman/KapeFiles
- Awesome-KAPE: https://github.com/AndrewRathbun/Awesome-KAPE
- EZ Tools: https://ericzimmerman.github.io/
- DFIR-ORC: https://dfir-orc.github.io , https://github.com/DFIR-ORC/dfir-orc-config
- FastIR Artifacts: https://github.com/OWNsecurity/fastir_artifacts
- ForensicArtifacts: https://github.com/ForensicArtifacts/artifacts
- WinPmem: https://github.com/Velocidex/WinPmem
- SANS "Results in seconds at the command line" (EZ Tools) poster: https://www.sans.org/posters/eric-zimmermans-results-in-seconds-at-the-command-line-poster/
