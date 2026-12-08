# Reference kit manifest

The kit these procedures were written and tested with (USB kit, Windows,
Linux and mobile notes). Binaries are **not** in this repository; this file
records what was used so that a rebuilt kit can be compared, and so that a
report can state exactly which collector produced the evidence.

If you download the same version from upstream and the hash differs, stop and
find out why (re-published release, different build, or tampering) before
using it.

## Versions and sources

| Tool | Version | Source | Licence | Redistributable |
|---|---|---|---|---|
| KAPE | 1.3.0.2 | https://www.kroll.com/kape (registration) | Kroll EULA (https://www.kroll.com/en/end-user-license-agreement); free for internal use, paid licence for client/commercial work | no |
| KapeFiles (Targets/Modules) | synced with `kape.exe --sync` | https://github.com/EricZimmerman/KapeFiles | MIT | yes |
| EZ Tools (KAPE `Modules\bin`) | bundled with KAPE 1.3.0.2 | https://ericzimmerman.github.io/ | MIT | yes |
| DFIR-ORC | v10.4.0 (`v10.4.0-x64-xp` capsule) | https://github.com/DFIR-ORC/dfir-orc/releases + https://github.com/DFIR-ORC/dfir-orc-config | LGPL-2.1 | yes (embedded third-party tools: check theirs) |
| FastIR Artifacts | Windows x64 / x86 builds (Python 3.10, PyInstaller) | https://github.com/OWNsecurity/fastir_artifacts/releases | LGPL-3.0 | yes |
| WinPmem mini | release v4.0.rc1, files `winpmem_mini_x64_rc2` (driver 2.0.1) + `winpmem_mini_x86` | https://github.com/Velocidex/WinPmem/releases | Apache-2.0 | yes |
| go-winpmem | 1.0-rc1, 1.0-rc2 (signed, amd64) | https://github.com/Velocidex/WinPmem/releases | Apache-2.0 | yes |
| DumpIt for Windows | 3.1.0.0 (x64, x86, ARM64) | https://www.magnetforensics.com/free-tools/ | Magnet Forensics EULA | no |
| UAC | 3.4.0 (2026-09-08) | https://github.com/tclahr/uac/releases | Apache-2.0 | yes |
| AVML | 0.20.0 | https://github.com/microsoft/avml/releases | MIT | yes |

Tools recommended in the procedures but not in the reference kit: 7-Zip
Extra (`7za.exe`), Sysinternals (`autorunsc`, `handle`, `Tcpvcon`, `Listdlls`,
embedded in the ORC capsule), PersistenceSniper, AndroidQF, Android
platform-tools, libimobiledevice, MVT, Aftermath.

## SHA-256

### Windows

```
6167472179d0b5b028560dcc84ea1a2e3cb2d7128dd18e4e9278263b86a4318b  FastCollect/kape/kape.exe
48788ffb46766a92e4574e4a318146e5ead36c03cca30eb03f6f2df50c79ce14  FastCollect/kape/gkape.exe
4603fb44b6b5dbda517edc847326884fb2f4b4655b2ca01d8d89c291b2a21f8d  FastCollect/Orc.exe   (custom capsule: unique to its build)
46b38047bd5966c3f0e247166e3ab4fa758180911ff5bf13c44c69557f163821  FastCollect/Fastir/FastIR-Artifacts-Windows-x64/fastir_artifacts/fastir_artifacts.exe
eca9bd970ccdb3b6fe8e8e84442eae1b6d52a6e4740cb6835e986287c9e82b91  FastCollect/Fastir/FastIR-Artifacts-Windows-x86/fastir_artifacts/fastir_artifacts.exe
a4d516b6fcaf3b5b1d4ee709ce86f8eabf1d8028b3a83101479b7568b933d21b  RamDump/winpmem/winpmem_mini_x64_rc2.exe
dc6a82fc6cfda792d3182e07de10adbfba42bf336ef269dbc40732c4b2ae052c  RamDump/winpmem/winpmem_mini_x86.exe
a3393055b904c65a0dcff94a193b685aec4ae43f89b08d9a972e3d683b9f07da  RamDump/winpmem/go-winpmem_amd64_1.0-rc1_signed.exe
86691bb4af2c17dd9ec4834c04a99ad51e04f780a07d1b05bc382a5d1892e0c4  RamDump/winpmem/go-winpmem_amd64_1.0-rc2_signed.exe
6a484c1db7718949c7027abde97e164c7e7e4e4214e3e29fe48ac4364c0cd23c  RamDump/DumpIt_ForWindows/x64/DumpIt.exe
60bc940f5f9a8b3fa09f0f07255eac09b7f37fb6375977fa9100fd72b647c8f9  RamDump/DumpIt_ForWindows/x64/Bin2Dmp.exe
6bf226539ac8fa7c379b5e5db97b2e20757e1b029e2e52e46c41279e616fc52e  RamDump/DumpIt_ForWindows/x64/Dmp2Bin.exe
f071aeedefab4061f18f94ad2b4280932b3061c40fdefb08735c54fba1e6363d  RamDump/DumpIt_ForWindows/x64/Dmp2Json.exe
49916a4e02ac0107525fafb0ae3c7abe49fdc56f90dc4ae20163ab55e9850ec0  RamDump/DumpIt_ForWindows/x64/Hibr2Bin.exe
639b293a78e8a807c5836a1192c08a51974b6e61bf707c4d11d877b0b3dfbf9b  RamDump/DumpIt_ForWindows/x64/Hibr2Dmp.exe
0c41d6ba5ec009c0b36a89a4b4f878bf185cb54311e23a9caf4799d2c9c58f70  RamDump/DumpIt_ForWindows/x64/Z2Dmp.exe
f4f353821178bdaf3e29b49db6e6d80c543081ac7a4312e5fdb5583b96815839  RamDump/DumpIt_ForWindows/x86/DumpIt.exe
5453e0e460f0df4286f6ff6f37d50257cd55f19577af1c1c3a4c608b53097d7d  RamDump/DumpIt_ForWindows/x86/Bin2Dmp.exe
889965eae2b5be770815c3b9ef2587128c1573a5ee9018c51e7a8481d81a78a8  RamDump/DumpIt_ForWindows/x86/Dmp2Bin.exe
2db2cf02578378618db61d26561134d387e2f3d9c9315de8c6b21bc85e8fbf0c  RamDump/DumpIt_ForWindows/x86/Dmp2Json.exe
5d701b04bae318650e2c48d0893033acec1f851c778e64375fba171007fe0f15  RamDump/DumpIt_ForWindows/x86/Hibr2Bin.exe
442ad7f2fcf747d943be92d177e56f6f5980241bf0bcd20610f7f45ccde752bd  RamDump/DumpIt_ForWindows/x86/Hibr2Dmp.exe
ee4ee7532f9eba528980a8c369dfa1b4b4f0aba27545b86a8e352728728dd9ae  RamDump/DumpIt_ForWindows/x86/Z2Dmp.exe
13bca00d0042748780b761fb93768754dfd96f48944e6cec75618cad93b3b5d5  RamDump/DumpIt_ForWindows/ARM64/DumpIt.exe
c7dd6401eaf65418523a3da6734d4a960e5b4e0dd77cb1a74f73f30bb469ee2c  RamDump/DumpIt_ForWindows/ARM64/Bin2Dmp.exe
1b957f1a0054010cc39089c22f18df8bba45c43ee352701edef157d28242ac8a  RamDump/DumpIt_ForWindows/ARM64/Dmp2Bin.exe
5d1344e96aa3d351abfdf86a594409908061d32993821a64478a0d9fa0e422e5  RamDump/DumpIt_ForWindows/ARM64/Hibr2Bin.exe
eb5fb972cc98c53264f3ebbfdbd4e092ace8102541a6e2896c65c1f575ab4c3f  RamDump/DumpIt_ForWindows/ARM64/Z2Dmp.exe
```

### Linux

```
a67010b08af2edf5a04d2f051a133e0d8e30853c308f055b8335e759609d6dc9  RamDump/AVML/avml                 (= uac-3.4.0/bin/linux/x86_64/avml)
79094391156f778db695cde0f84c36c3ad16987b51d80ea02f4a2ffe703b9f47  RamDump/AVML/avml-minimal
d3fa9285e94ad4268cb7ed20a62d8bd7b1ac4561e191b8a82654864b4541b3ad  RamDump/AVML/avml-aarch64
eef365674a9a8cdfa79da8ff1ad4bcb92db0705b32c07f7ca0efc361e543581e  RamDump/AVML/avml-minimal-aarch64
8c05b89d5ff6393e6673c9999af96bd2091a67e6d31ee79062de51e3da54fc23  RamDump/AVML/avml-armv6b
762f5ac342c5e4cef4d56b841449731492395c0e1a97fc19503c196fad9bd730  RamDump/AVML/avml-minimal-armv6b
da1e8f7cdf5d1084cac76a6e8a316aea901cae527ba771c36827d9e5d01a9ab1  RamDump/AVML/avml.exe
```

## Configuration carried by the reference kit

Everything else in the kit is stock upstream content. The deliberate choices:

- **FastIR** `fastir_artifacts.ini`: `include = Essentials`, `sha256 = True`
  (see [windows.md](windows.md#fastir-artifacts)).
- **DFIR-ORC** capsule: `dfir-orc-config` WolfLauncher configuration with the
  archives `ORC_General` (mandatory), `ORC_Memory`, `ORC_FastFind`,
  `ORC_Offline`, `ORC_Debug` (optional), Sysinternals + PersistenceSniper
  embedded, DumpIt command disabled (see [windows.md](windows.md#dfir-orc)).
- **KAPE**: synced Targets/Modules, EZ Tools in `Modules\bin`; `gkape.settings`
  holds no credentials (only the GUI skin).
- **UAC**: 3.4.0 release as published; `uac.conf` and `macos.conf` hold the upstream defaults described in [linux.md](linux.md#run).
