---
name: dfir-triage
description: Artifact inventory and identification for DFIR cases. Use in the first minutes of a case, when a new artifact appears, or whenever you are unsure what a file actually is. Produces the inventory and the what-is-this decision.
---

# Artifact triage

## Step 1: inventory the case directory

```bash
find /shared/artifacts -type f -exec ls -la {} \;
find /shared/artifacts -type f -exec file {} \;
md5sum /shared/artifacts/* > /shared/analysis/hashes.md5
dfir-inventory
```

Record for each file: path, size, type, md5, first impression. A file that claims to be a log but is actually a disk image costs an hour if you skip this step.

## Step 2: what-is-this-artifact decision table

Use `file` output plus size and extension. When in doubt, hexdump the first 64 bytes and match the magic.

| You see | Magic / clue | It is | First tool |
|---|---|---|---|
| Large file, several GB, E01/raw/dd | EVF magic \x45\x56\x46 or none | Disk image | `mmls`, ewfmount if E01 |
| Sparse raw file, RAM-sized (4-64 GB), random content | none | Memory dump | `vol -f` windows.info |
| .evtx | ElfChnk\x00 or ElfFile\x00 | Windows event log | hayabusa, evtxecmd |
| NTUSER.DAT, SOFTWARE, SYSTEM, SAM, UsrClass.dat, amcache.hve | regf | Registry hive | regripper, RECmd |
| MFT | record header, named MFT | NTFS master file table | mftecmd, analyzemft |
| .pf in a Prefetch dir | starts 0x11 0x00 ... 0x53 0x43 0x41 ("SCA") | Windows prefetch | PECmd |
| .lnk | 0x4C 0x00 0x00 0x00 | Shell link | LECmd |
| .pcap / .pcapng | \xd4\xc3\xb2\xa1 (or reversed) / \x0a\x0d\x0d\x0a | Packet capture | tshark -r, capinfos |
| .tar.gz with data/, system/ dirs | tar | Android backup or adb pull | aleapp, rleapp |
| Manifest.plist, Status.plist dirs | plist | iOS backup | ileapp |
| .apk | zip with AndroidManifest.xml inside | Android app | apktool, jadx |
| .exe, .dll | MZ header | Windows binary | capa, r2 |
| .docm, .xlsm, OLE \xd0\xcf\x11\xe0 | OLE or zip with vbaProject.bin | Office with macros | olevba |
| .pdf | %PDF | Document | pdfid, peepdf |
| firmware.bin, mixed squashfs chunks | varies | Firmware image | binwalk -Me |
| .lime or dump with LiME magic | \x4c\x69\x4d\x45 | Linux memory dump | vol -f linux.* |
| tracev3, .logarchive | varies | macOS unified log | adtimeline |

## Step 3: hostname and clock sanity

Before analysis, answer for each source: which host, which timezone, what clock skew? An evtx from a different machine than the disk image is a case-shape change; surface it to the operator, do not merge timelines blindly.

## Step 4: pick the order

Rank artifacts by expected value for the operator's questions:
1. The artifact that directly answers the question (often evtx or the memory dump).
2. Supporting artifacts that can confirm or refute (prefetch, amcache, MFT, pcap).
3. Long-tail artifacts (registry details, mobile) only when a lead points there.

Write the ranking into `/shared/analysis/inventory.md` and start with rank 1.
