# Host -> guest service forwarding, used by every host.
#
# Makes the host's local model server (Ollama or any OpenAI-compatible
# server on 127.0.0.1:11434) reachable as localhost:11434 inside the guest,
# so the baked opencode `ollama` provider and the forensic omo config work
# unchanged.
#
# QEMU's user netdev (slirp, injected by the runner) already maps 10.0.2.2 to
# the host's loopback; `hostfwd` only works host->guest, so the relay lives
# guest-side: socat accepts on the guest loopback and connects to 10.0.2.2
# per connection. Nothing is required on the host: when nothing listens on
# 11434 the connections are simply refused.
{
  pkgs,
  ...
}: {
  systemd.services.host-port-forward-11434 = {
    description = "Forward guest localhost:11434 to the host's 127.0.0.1:11434";
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.socat}/bin/socat TCP-LISTEN:11434,bind=127.0.0.1,fork,reuseaddr TCP:10.0.2.2:11434";
      Restart = "always";
      RestartSec = 1;
    };
  };
}
