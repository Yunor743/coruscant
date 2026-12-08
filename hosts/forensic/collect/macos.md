# macOS collection

Live triage of a suspected-compromised Mac. Read [../COLLECT.md](../COLLECT.md)
first. The kit drive appears under `/Volumes/KIT`, the output drive under
`/Volumes/OUT`.

```bash
OUT=/Volumes/OUT/$(hostname -s)_$(date -u +%Y%m%dT%H%M%SZ); mkdir -p "$OUT"
date -u; sw_vers; uname -a; csrutil status; fdesetup status
```

## Before collecting: permissions

macOS privacy controls (TCC) silently hide most user data (Mail, Messages,
Safari, Desktop/Documents, some logs) even from root. Give **Full Disk
Access** to the terminal you will use (System Settings → Privacy & Security →
Full Disk Access), and note in your report that you did so. Without it the
collection looks complete but is not.

Files downloaded by a browser carry `com.apple.quarantine`; if Gatekeeper
blocks a kit binary, clear the attribute on the **kit**, never on the target:
`xattr -dr com.apple.quarantine /Volumes/KIT/...`.

## Quick win

```bash
cd /Volumes/KIT/Linux/FastCollect/uac-*/
sudo ./uac -p ir_triage "$OUT"                                 # live response + artifacts
sudo log collect --output "$OUT/$(hostname -s).logarchive"     # unified logs (add --last 7d to limit)
shasum -a 256 "$OUT"/* | tee "$OUT.sha256"
```

## UAC

The same UAC folder as for Linux (see [linux.md](linux.md)); it detects macOS
and loads `config/macos.conf`, which skips the duplicate firmlinked paths
(`/System/Volumes/Data/...`, `/System/Volumes/Update`) and
`~/Library/CloudStorage` so the collection does not double in size or pull
whole cloud drives.

`ir_triage` gathers live response (including `launchctl`), startup items and
launch agents/daemons, shell histories, SSH, system logs and FSEvents, the raw
unified log files (`/private/var/db/diagnostics`, `uuidtext`), quarantine
events, KnowledgeC, Biome, TCC databases, packages, and the bodyfile.
`log collect` is still worth running: it produces a self-contained
`.logarchive` that `log show` and plaso read directly. For a mounted image of
another Mac: `./uac -p offline -m /Volumes/evidence -s macos "$OUT"`.

## Built-in collectors

| Command | Gives |
|---|---|
| `sudo log collect --output X.logarchive [--last 3d \| --start "YYYY-MM-DD HH:MM:SS"]` | unified logs (`log show --archive X.logarchive` to read; the VM's `log2timeline` parses them) |
| `sudo sysdiagnose -f "$OUT"` | large archive: logs, process list, network state, spindumps, configuration profiles (takes minutes) |
| `sudo profiles show -all` / `sudo systemextensionsctl list` / `kmutil showloaded` | MDM profiles, system extensions, kexts: common persistence |

## Alternatives

- Aftermath (Jamf, open source, macOS-native collection + analysis):
  https://github.com/jamf/aftermath
- FastIR Artifacts' `DarwinEssentials` group (defined in its `own.yaml`)
  covers Apple logs, launch agents/daemons, kexts, quarantine events, mail,
  user directories, Wi-Fi and Bluetooth plists if you use a macOS build.

## Memory

There is no maintained public RAM acquisition tool for current macOS: Apple
Silicon and SIP block physical memory access, and the Intel-era tools
(OSXPmem, MacPmem) are abandoned. Capture the volatile state through UAC live
response (processes, open files, network connections) and `sysdiagnose`
instead, and do not reboot the machine: FileVault keys and running malware
disappear with it.

## References

- UAC: https://github.com/tclahr/uac
- Apple unified logging: `man log`
- Aftermath: https://github.com/jamf/aftermath
