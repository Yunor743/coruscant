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

  # Optional read-only secrets share injected by the runner when
  # $CORUSCANT_SECRETS_DIR (default ~/.coruscant-secrets) exists on the host.
  # nofail keeps the boot healthy when the runner did not inject it (then the
  # VM stays credential-less).
  fileSystems."/mnt/secrets" = {
    device = "host-secrets";
    fsType = "9p";
    options = [
      "trans=virtio"
      "version=9p2000.L"
      "msize=65536"
      "ro"
      "nofail"
      "x-systemd.mount-timeout=10"
      "x-systemd.after=systemd-modules-load.service"
    ];
  };

  # Link harness provider configs from the secrets share into root's home
  # (/root is ephemeral: the symlinks must be recreated every boot).
  systemd.services.harness-config-link = {
    description = "Link harness provider configs from the secrets share";
    wantedBy = [ "multi-user.target" ];
    # After home-manager activation too: home-manager writes its own
    # dotfiles (opencode.jsonc, ...) and refuses to clobber pre-existing
    # files - the secrets links must be applied AFTER it, overriding the
    # baked ones when the user provided overrides.
    after = [ "local-fs.target" "home-manager-root.service" ];
    serviceConfig.Type = "oneshot";
    script = ''
      if [ ! -d /mnt/secrets ]; then
        echo "harness-config-link: no secrets share, staying credential-less"
        exit 0
      fi
      if [ -d /mnt/secrets/omo ]; then
        mkdir -p /root/.omo/agent
        for f in /mnt/secrets/omo/agent/*; do
          [ -e "$f" ] && ln -sfn "$f" "/root/.omo/agent/$(basename "$f")"
        done
        [ -f /mnt/secrets/omo/omo.jsonc ] && \
          ln -sfn /mnt/secrets/omo/omo.jsonc /root/.omo/omo.jsonc
      fi
      # When no omo auth.json is provided, fall back to the opencode one:
      # both use the identical {"provider": {"type": "api_key", ...}}
      # schema, so one credential file feeds both harnesses. omo setup then
      # only has to import the providers/models from opencode.jsonc.
      if [ ! -e /root/.omo/agent/auth.json ] && [ -f /mnt/secrets/opencode/auth.json ]; then
        mkdir -p /root/.omo/agent
        ln -sfn /mnt/secrets/opencode/auth.json /root/.omo/agent/auth.json
      fi
      if [ -d /mnt/secrets/opencode ]; then
        mkdir -p /root/.local/share/opencode /root/.config/opencode
        [ -f /mnt/secrets/opencode/auth.json ] && \
          ln -sfn /mnt/secrets/opencode/auth.json /root/.local/share/opencode/auth.json
        [ -f /mnt/secrets/opencode/opencode.jsonc ] && \
          ln -sfn /mnt/secrets/opencode/opencode.jsonc /root/.config/opencode/opencode.jsonc
      fi
      echo "harness-config-link: provider configs linked"
    '';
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
