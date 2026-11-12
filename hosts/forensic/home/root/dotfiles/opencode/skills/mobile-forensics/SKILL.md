---
name: mobile-forensics
description: iOS and Android analysis with ILEAPP, ALEAPP, RLEAPP, apktool, jadx and MobSF. Use when the case contains mobile backups, adb pulls, or APK files.
---

# Mobile forensics

## Identify the artifact first

- Directory with Manifest.plist / Status.plist: iOS iTunes backup, use ileapp
- .tar.gz with data/, system/ or an adb pull tree: Android, use aleapp (tar/backup) or rleapp (rooted dump)
- .apk: application, use apktool/jadx and triage with mobsf

## iOS with ileapp

```bash
ileapp -t /shared/artifacts/ios_backup/ -o /shared/analysis/ileapp/
```

Read the html report top level first, then the csvs. High-value modules: calls, sms/imessage, wifi networks, geodata, notifications, Safari history, app plists. The kml export (-k) gives a map-ready track of location artifacts.

## Android with aleapp / rleapp

```bash
aleapp -t /shared/artifacts/android.tar -o /shared/analysis/aleapp/
rleapp -i /shared/artifacts/android_fs/ -o /shared/analysis/rleapp/
```

High-value modules: sms/mms, call logs, contacts, web history, accounts, usagestats, installed apps, gps locations. Rleapp covers rooted dumps with system-level databases.

## APK analysis

```bash
apktool d /shared/artifacts/app.apk -o /shared/analysis/apktool/app
jadx -d /shared/analysis/jadx/app /shared/artifacts/app.apk
```

Static triage checklist, in order:
1. AndroidManifest.xml: permissions (SMS, contacts, location, accessibility), exported components, boot receivers.
2. mobsfscan over the decompiled tree for known insecure patterns.
3. jadx sources: network endpoints (grep for https:// and api keys), crypto usage, packer indicators.
4. res/values/strings.xml often leaks C2 config without code review.

```bash
mobsfscan /shared/analysis/jadx/app/ --json -o /shared/analysis/mobsf/scan.json
```

Dynamic checks (frida) only when the operator asked and a device or emulator is available. Static analysis alone answers most "what does this app do" questions.

## Report tie-in

Mobile findings go into the same master timeline with the same verification rules. Phone timestamps are usually UTC in the database but displayed local; calibrate against one known event.
