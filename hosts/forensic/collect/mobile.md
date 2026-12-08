# Mobile collection (iOS, Android)

Logical acquisition of a phone suspected of compromise (spyware, stalkerware,
malicious app). Read [../COLLECT.md](../COLLECT.md) first. Full file-system or
physical extractions need commercial tools or exploits and are out of scope:
this page covers what an open-source kit can do with the owner's consent and
passcode.

## Before touching the phone

- Document: model, OS version, IMEI/serial if visible, battery level, network
  state, whether it was unlocked since the last reboot.
- **Do not reboot or let it die.** An unlocked-since-boot phone (AFU) exposes
  far more than a freshly booted one (BFU). Keep it charged.
- Isolate it from remote commands (wipe, spyware cleanup): airplane mode,
  then re-enable Wi-Fi only if the acquisition needs it, or a Faraday bag.
  Write down the time you did it.
- The collection workstation must be one you trust (ideally a clean laptop
  booted for the purpose), since the phone will be paired with it.

## iOS

Tools: libimobiledevice (`idevicebackup2`, `ideviceinfo`; https://libimobiledevice.org,
`nix shell nixpkgs#libimobiledevice`), or Finder/iTunes on macOS/Windows.

```bash
ideviceinfo > "$OUT/ideviceinfo.txt"                      # trust the computer on the phone first
idevicebackup2 -i encryption on                           # set a backup password: encrypted backups contain much more
idevicebackup2 backup --full "$OUT/ios_backup"
```

An **encrypted** backup includes keychain items, Health, Wi-Fi networks,
call history and Safari history that an unencrypted one omits. Record the
backup password in the custody form; it is needed to decrypt.

Also take a sysdiagnose on the phone (volume up + volume down + side button
for ~1 s, then Settings → Privacy & Security → Analytics & Improvements →
Analytics Data → `sysdiagnose_...`, share via AirDrop/cable): it holds process
and crash logs used by spyware detection.

Analysis:

```bash
nix shell nixpkgs#mvt -c mvt-ios download-iocs
nix shell nixpkgs#mvt -c mvt-ios decrypt-backup -p 'PASSWORD' -d ios_decrypted ios_backup/<UDID>
nix shell nixpkgs#mvt -c mvt-ios check-backup -o mvt_ios ios_decrypted
ileapp -t itunes -i ios_decrypted -o ileapp_out          # in the forensic VM, skill mobile-forensics
```

## Android

Tools: Android platform-tools (`adb`; `nix shell nixpkgs#android-tools`) and
AndroidQF (https://github.com/mvt-project/androidqf), which drives `adb` to
collect everything MVT needs. Both need **USB debugging** (Settings → About →
tap Build number 7 times → Developer options → USB debugging). Enabling it
changes the device: note it and disable it afterwards.

```bash
adb devices                                               # accept the RSA prompt on the phone
./androidqf -o "$OUT/androidqf"                           # interactive: choose what to collect (APKs, backup, logs...)
adb bugreport "$OUT/bugreport.zip"                        # system logs, dumpsys, package list
adb shell pm list packages -f -i -U > "$OUT/packages.txt"
```

AndroidQF ships prebuilt binaries for Linux, Windows and macOS: keep all three
in the kit's `Android/` folder so any workstation will do.

Analysis:

```bash
nix shell nixpkgs#mvt -c mvt-android download-iocs
nix shell nixpkgs#mvt -c mvt-android check-androidqf -o mvt_android androidqf/
nix shell nixpkgs#mvt -c mvt-android check-bugreport -o mvt_bugreport bugreport.zip
aleapp -t zip -i bugreport.zip -o aleapp_out             # in the forensic VM
apktool / jadx / mobsf on suspicious APKs                 # skill mobile-forensics
```

## References

- MVT (Mobile Verification Toolkit): https://docs.mvt.re/en/latest/
- AndroidQF: https://github.com/mvt-project/androidqf
- MobSF: https://github.com/MobSF/Mobile-Security-Framework-MobSF
- iLEAPP / ALEAPP: https://github.com/abrignoni/iLEAPP , https://github.com/abrignoni/ALEAPP
- libimobiledevice: https://libimobiledevice.org
- Amnesty Security Lab IOCs (used by `download-iocs`): https://github.com/AmnestyTech/investigations
