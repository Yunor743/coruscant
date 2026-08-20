{
  ...
}: {

  microvm = {
    hypervisor = "qemu";
    mem = 8192;
    vcpu = 4;
    writableStoreOverlay = "/nix/.rw-store";
    registerClosure = true;

    # Networking, store overlay, and the QMP socket are injected at runtime by
    # the coruscant runner so that multiple instances can run in parallel.
    interfaces = [];
    forwardPorts = [];
    volumes = [];
    socket = null;

    extraArgsScript = ''
      if [ -f "''${CORUSCANT_EXTRA_ARGS_FILE:-/nonexistent}" ]; then
        cat "''$CORUSCANT_EXTRA_ARGS_FILE"
      fi
    '';

    qemu.extraArgs = [
      "-device" "virtio-net-pci,netdev=net0,mac=02:00:00:01:01:01,romfile="
      "-device" "virtio-blk-pci,drive=vd0"
    ];

    shares = [
      {
        tag = "ro-store";
        source = "/nix/store";
        mountPoint = "/nix/.ro-store";
        proto = "9p";
      }
      {
        tag = "host-shared";
        source = ".";
        mountPoint = "/shared";
        proto = "9p";
        readOnly = false;
      }
    ];
  };

}

