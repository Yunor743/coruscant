
# Coruscant

A framework providing sandboxed & autonomous AI Agents that collaborate with humans for augmented cybersecurity practitioner

## Features
- Sandboxing using [microvm.nix](https://github.com/microvm-nix/microvm.nix)
- Unrestricted & autonomous agents via [omo](https://github.com/code-yeongyu/oh-my-openagent)
- Collaborate with AI using [herdr](https://herdr.dev/)

## One-liners

### On NixOS (with flakes)

```bash
nix run github:Yunor743/coruscant#reverse
```

### On others *nix distros

```bash
sudo docker run -v $(pwd):/workspace -w /workspace --rm -it --device /dev/kvm --privileged nixos/nix nix run --extra-experimental-features 'nix-command flakes' github:Yunor743/coruscant#reverse
```

The app boots the MicroVM headless and connects you via SSH on a free dynamic port (`localhost:2222` and up, reported on launch) for a smooth interactive session.
Multiple instances can run concurrently: each one gets its own SSH port, QMP socket, and a fresh writable-store overlay in `$TMPDIR/coruscant-<name>-<hash>/`.
Type `exit` to leave; the VM shuts down automatically.
Boot logs are kept per-instance in the same directory for debugging.

### One-shot mode

Pass a command after `--` to run it inside the VM as soon as it boots; the VM
shuts down automatically when the command finishes and the command's exit code is propagated:

```bash
nix run .#research -- opencode run "inspect this codebase"
nix run .#research -- uname -a
nix run .#research -- ls /shared
```

---

## Known issue
Running from a DrvFs path (`/mnt/c/...`) fails because UNIX domain sockets aren't supported on Windows filesystems.
**Workaround:** Run from a native Linux directory:

```bash
mkdir -p ~/tmp && cd ~/tmp
# then run the docker command
```

