{
  config,
  nixpkgs,
  system,
  pkgs,
  ...
}: {
  imports = [
    ./microvm.nix
    ../../common/harness-config.nix
    ../../common/host-port-forward.nix
  ];

  networking.hostName = "coruscant-reverse";

  systemd.tmpfiles.rules = [
    "d /nix/.rw-store/nix-build 0755 root root -"
  ];

  # The runner injects a fresh 10 GiB ext4 image as the store overlay
  # (/dev/vdb — the erofs store is /dev/vda). Mount it on the writable overlay
  # so heavy nix/RE work doesn't fill the RAM-backed tmpfs root.
  fileSystems."/nix/.rw-store" = {
    device = "/dev/vdb";
    fsType = "ext4";
    neededForBoot = true;
  };

  # The local project directory is shared read-only by the runner as a 9p share
  # tagged "host-shared" (microvm can no longer declare it, otherwise it would
  # re-introduce the shared-memory NUMA topology).
  fileSystems."/shared" = {
    device = "host-shared";
    fsType = "9p";
    options = [
      "trans=virtio"
      "version=9p2000.L"
      "msize=65536"
      "ro"
      "x-systemd.after=systemd-modules-load.service"
    ];
  };

  nix = {
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      sandbox = false;
      build-dir = "/nix/.rw-store/nix-build";
    };
    registry.nixpkgs.flake = nixpkgs;
  };

  networking.firewall.allowedTCPPorts = [ 22 ];

  services.getty.autologinUser = "root";
  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "yes";
  };
  services.r2mcp.enable = true;

  environment.systemPackages = with nixpkgs.legacyPackages.${system}; [
    # nix
    git
    pkg-config
    herdr
    nodejs
  ];

  users.users.root = {
    initialPassword = "coruscant";
  };

}

