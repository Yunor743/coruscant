# Host -> guest service forwarding, used by every host.
#
# Makes the host's local model server (Ollama or any OpenAI-compatible
# server on 127.0.0.1:11434) reachable as localhost:11434 inside the guest,
# so the baked opencode `coruscant` provider and the forensic omo config work
# unchanged.
#
# QEMU's user netdev (slirp, injected by the runner) already maps 10.0.2.2 to
# the host's loopback; `hostfwd` only works host->guest, so the relay lives
# guest-side: socat accepts on the guest loopback and connects to 10.0.2.2
# per connection. Nothing is required on the host: when nothing listens on
# 11434 the connections are simply refused.
#
# The guest side is always localhost:11434. The HOST port defaults to 11434
# and is overridden by the runner's --host-port=N, which writes
# /run/coruscant/host-port and restarts this service once SSH is up.
{
  pkgs,
  ...
}: {
  systemd.services.host-port-forward-11434 = {
    description = "Forward guest localhost:11434 to the host's 127.0.0.1:11434 (or --host-port)";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    script = ''
      port=11434
      if [ -r /run/coruscant/host-port ]; then
        port="$(cat /run/coruscant/host-port)"
      fi
      exec ${pkgs.socat}/bin/socat TCP-LISTEN:11434,bind=127.0.0.1,fork,reuseaddr TCP:10.0.2.2:"$port"
    '';
    serviceConfig = {
      Restart = "always";
      RestartSec = 1;
    };
  };
}
