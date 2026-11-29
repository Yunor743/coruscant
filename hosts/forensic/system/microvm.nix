{
  lib,
  ...
}: {

  microvm = {
    hypervisor = "qemu";
    mem = 8192;
    vcpu = 4;
    writableStoreOverlay = "/nix/.rw-store";
    registerClosure = true;
    # Keep the store as a read-only disk image (erofs) instead of a live 9p
    # share: this removes the shared-memory NUMA topology that microvm emits for
    # any share, which is what lets the runner override -m/-smp at runtime.
    storeOnDisk = true;

    # Networking, store overlay, host-shared 9p, and the QMP socket are
    # injected at runtime by the coruscant runner so that multiple instances
    # can run in parallel and override CPU/RAM.
    interfaces = [];
    forwardPorts = [];
    volumes = [];
    socket = null;

    extraArgsScript = ''
      if [ -f "''${CORUSCANT_EXTRA_ARGS_FILE:-/nonexistent}" ]; then
        cat "''${CORUSCANT_EXTRA_ARGS_FILE}"
      fi
    '';

    # Non-PCI device variants: with no shares/graphics, requirePci is false and
    # the machine runs with pcie=off.
    qemu.extraArgs = [
      "-device" "virtio-net-device,netdev=net0,mac=02:00:00:02:01:01"
      "-device" "virtio-blk-device,drive=vd0"
    ];

    shares = [];
  };

  # No udev hardware database: a headless virtio MicroVM has no use for its
  # keyboard/mouse/sensor quirks, and building hwdb.bin (systemd-hwdb
  # --root=$PWD update) fails with EACCES in some hosts' build sandboxes
  # ("Failed to chase and open directory '/buildetc/udev/hwdb.d'"),
  # whatever the systemd version. Dropping it removes that derivation from
  # the closure; NixOS does not ship systemd-hwdb-update.service, so nothing
  # regenerates it at boot.
  environment.etc."udev/hwdb.bin".enable = lib.mkForce false;

}
