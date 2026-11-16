# Shared harness-configuration injection, used by every host.
#
# The coruscant runner injects a second read-only 9p share from
# $CORUSCANT_SECRETS_DIR (default ~/.coruscant) when that directory exists on
# the host (fsdev id=fs2, mount_tag=host-secrets). This module mounts it at
# /mnt/secrets and links the provider configs (opencode, omo) into root's
# home. /root is ephemeral: the links are recreated every boot.
#
# Without the secrets directory the runner injects nothing and this module's
# mount is skipped via nofail: the guest stays credential-less.
{
  config,
  pkgs,
  lib,
  ...
}: {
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

  systemd.services.harness-config-link = {
    description = "Link harness provider configs from the secrets share";
    wantedBy = [ "multi-user.target" ];
    # After home-manager activation too: home-manager writes its own
    # dotfiles (opencode.jsonc, ...) and refuses to clobber pre-existing
    # files - the secrets links must be applied AFTER it, overriding the
    # baked ones when the user provided overrides.
    after = [ "local-fs.target" "home-manager-root.service" ];
    # The systemd default PATH lacks /root/.nix-profile/bin, where home
    # packages (omo, opencode) live. Do NOT rely on PATH here (the NixOS
    # `path` option appends /bin to each entry, which breaks already-complete
    # bin directories): detect omo by absolute locations instead.
    serviceConfig.Type = "oneshot";
    script = ''
      if [ ! -d /mnt/secrets ]; then
        echo "harness-config-link: no secrets share, staying credential-less"
        exit 0
      fi
      if [ -d /mnt/secrets/opencode ]; then
        mkdir -p /root/.local/share/opencode /root/.config/opencode
        [ -f /mnt/secrets/opencode/auth.json ] && \
          ln -sfn /mnt/secrets/opencode/auth.json /root/.local/share/opencode/auth.json
        [ -f /mnt/secrets/opencode/opencode.jsonc ] && \
          ln -sfn /mnt/secrets/opencode/opencode.jsonc /root/.config/opencode/opencode.jsonc
      fi
      # omo is only installed on some hosts (forensic); link its config only
      # when the binary exists (absolute locations - no PATH dependency).
      if [ -x /root/.nix-profile/bin/omo ] || [ -x /etc/profiles/per-user/root/bin/omo ] || [ -x /run/current-system/sw/bin/omo ]; then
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
      fi
      echo "harness-config-link: provider configs linked"
    '';
  };
}
