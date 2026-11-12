---
name: windows-forensics
description: Analysis of Windows artifacts, evtx, registry hives, MFT, prefetch, amcache, LNK files and shellbags, with eztools, hayabusa, chainsaw, regripper and plaso. Use when the case contains any Windows artifact.
---

# Windows forensics

All outputs to `/shared/analysis/<tool>/`. Log commands in `/shared/analysis/command-log.md`.

## Event logs (evtx)

Two fast sweeps first, then targeted parsing:

```bash
hayabusa -d /shared/artifacts/evtx -o /shared/analysis/hayabusa/csv -q
chainsaw hunt /shared/artifacts/evtx -s /opt/rules/sigma --mapping mappings/sigma-event-id.yml --csv -o /shared/analysis/chainsaw-sigma/
```

Then flatten everything for targeted search and timelines:

```bash
evtxecmd -d /shared/artifacts/evtx --csv --dedup -f --out /shared/analysis/evtxecmd/
```

High-value event ids: 4624/4625 (logon, check the logon type: 3 = network, 10 = RDP), 4672 (admin logon), 4720/4726 (account created/deleted), 4698 (scheduled task), 7045 (service install), 4688 (process creation, needs audit policy), 4104 (PowerShell script block), Sysmon ids 1/3/7/8/11/13 (process, network, image load, remote thread, file create, registry).

When hayabusa and chainsaw disagree, dig into the raw csv yourself. Automated rule hits are leads, not findings.

## Registry

```bash
regripper -r /shared/artifacts/registry/NTUSER.DAT -a
RECmd --bn /opt/eztools/BatchExamples/Kroll_Batch.reb --d /shared/artifacts/registry/ --csv /shared/analysis/recmd/
```

Persistence places: HKLM/HKCU CurrentVersion\Run and RunOnce, Winlogon Shell/Userinit, SYSTEM\CurrentControlSet\Services, scheduled task keys. Userassist for program launch counts, Shimcache/AppCompatCache and Amcache for execution evidence. MRU lists under Explorer for document history.

## MFT and USN journal

```bash
mftecmd -f /shared/artifacts/MFT --csv /shared/analysis/mftecmd/ --body /shared/analysis/mftecmd/mft.body
mftecmd -f /shared/artifacts/UsnJrnl --csv --usn
```

The MFT answers "did this file exist and when". Search the csv for the suspicious file names from other findings. Deleted records often remain; check for them when a file vanishes mid-case.

## Prefetch and amcache

```bash
PECmd -d /shared/artifacts/C/Windows/Prefetch --csv /shared/analysis/pecmd/
AmcacheParser -f /shared/artifacts/registry/amcache.hve --csv /shared/analysis/amcache/ -i
```

Prefetch shows execution with run counts and last-run times (Win10+ batches some timestamps; report what the parser says, do not guess). Amcache file entries carry sha1 hashes, good for known-bad lookups.

## LNK and shellbags

```bash
LECmd -d /shared/artifacts/C/Users/<user>/AppData/Roaming/Microsoft/Windows/Recent --csv /shared/analysis/lecmd/ --all
SBECmd -d /shared/artifacts/C/Users/<user> --csv /shared/analysis/sbecmd/
```

LNK files prove a file was opened, from where, sometimes the source volume serial. Shellbags prove a folder was browsed even after deletion.

## Timeline

Feed every bodyfile and csv into one master timeline, either through plaso (log2timeline then psort -o l2t_csv) or by concatenating normalized UTC csvs. Build the intrusion window, then expand it.
