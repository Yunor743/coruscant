{
  config,
  nixpkgs,
  system,
  pkgs,
  ...
}: {
  imports = [
    ./microvm.nix
    ./dfir.nix
    ../../common/harness-config.nix
    ../../common/host-port-forward.nix
  ];

  networking.hostName = "coruscant-forensic";

  systemd.tmpfiles.rules = [
    "d /nix/.rw-store/nix-build 0755 root root -"
  ];

  # The runner injects a fresh 10 GiB ext4 image as the store overlay
  # (/dev/vdb — the erofs store is /dev/vda). Mount it on the writable overlay
  # so heavy nix/DFIR work doesn't fill the RAM-backed tmpfs root.
  fileSystems."/nix/.rw-store" = {
    device = "/dev/vdb";
    fsType = "ext4";
    neededForBoot = true;
  };

  # The local project directory is shared read-write by the runner as a 9p
  # share tagged "host-shared" (microvm can no longer declare it, otherwise it
  # would re-introduce the shared-memory NUMA topology).
  # On the forensic host it MUST stay read-write: the autonomous analyst reads
  # the case artifacts from /shared and writes its findings and final typst
  # report back there.
  fileSystems."/shared" = {
    device = "host-shared";
    fsType = "9p";
    options = [
      "trans=virtio"
      "version=9p2000.L"
      "msize=65536"
      "x-systemd.after=systemd-modules-load.service"
    ];
  };

  # Secrets share + harness config links come from the shared module.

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

  # zsh is the default shell of the forensic analyst (exegol-style workflow:
  # fzf history search, autosuggestions, syntax highlighting).
  programs.zsh.enable = true;

  virtualisation.docker.enable = true;

  environment.systemPackages = with nixpkgs.legacyPackages.${system}; [
    # nix
    git
    pkg-config
    herdr
    nodejs
  ];

  users.users.root = {
    initialPassword = "coruscant";
    shell = pkgs.zsh;
  };

}
