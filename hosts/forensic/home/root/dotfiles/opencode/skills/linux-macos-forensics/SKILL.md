---
name: linux-macos-forensics
description: Analysis of Linux and macOS artifacts, syslog, auth.log, journald, /var artifacts, macOS unified logs and fsevents. Use when the case contains Linux or macOS evidence.
---

# Linux and macOS forensics

## Linux logs

Log locations on a mounted filesystem or a dissect target:

- /var/log/syslog, /var/log/messages: general system log
- /var/log/auth.log (Debian) or /var/log/secure (RHEL): ssh, sudo, su
- /var/log/wtmp, btmp, lastlog: `last -f`, `lastb -f`, `lastlog -f`
- journald: /var/log/journal/; query offline with `journalctl --directory=/shared/artifacts/journal --no-pager`

Key questions: successful ssh logins (Accepted for / Failed password for), sudo invocations, new users in /etc/passwd, cron jobs in /etc/cron*, systemd units in /etc/systemd/system, bash history in /home/*/.bash_history, crontabs in /var/spool/cron.

```bash
grep -a 'Accepted\|Failed password\|session opened' /shared/artifacts/varlog/auth.log*
journalctl --directory=/shared/artifacts/journal -p warning --no-pager > /shared/analysis/journal/warnings.txt
target-query -f /shared/artifacts/evidence.tar system.users ssh.authorized_keys
```

Persistence places: /etc/rc.local, ~/.ssh/authorized_keys, /etc/ld.so.preload, udev rules, systemd timers, /etc/cron.{d,daily,hourly}.

## /var artifacts

- /var/log/wtmp and btmp: login sessions and brute-force evidence
- /var/log/audit/audit.log: syscall-level audit trail (`ausearch -i --file`)
- /tmp, /var/tmp, /dev/shm: executables in world-writable dirs are a red flag
- /var/lib/docker/: container layers, check for miners

## macOS

- Unified logs: tracev3 archives go through `adtimeline`; a .logarchive can be read with `log show --archive` if the log tool is available.
- fsevents: on an APFS image, read the .fseventsd records on the volume; they give file create/delete/rename history.
- Key places: /var/db/receipts (pkg install history), LaunchAgents and LaunchDaemons under /Library, /System/Library and ~/Library, /private/var/db/dslocal (local accounts).
- Unified log keywords: sshd, sudo, Authorization, tccd (permission changes), session events.

## Timeline

Same rule as windows: one master UTC timeline. journald and unified logs carry timezone metadata; syslog often does not, assume host-local and document it.
