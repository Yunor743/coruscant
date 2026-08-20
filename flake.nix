{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    microvm.url = "github:microvm-nix/microvm.nix";
    r2mcp-nix = {
      url = "github:Yunor743/radare2-mcp.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs = { self, nixpkgs, microvm, ... } @ inputs :
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      mkHost = name: hostModule:
        let
          config = nixpkgs.lib.nixosSystem {
            inherit system;
            specialArgs = { inherit inputs nixpkgs system; };
            modules = [
              microvm.nixosModules.microvm
              inputs.home-manager.nixosModules.home-manager
              inputs.r2mcp-nix.nixosModules.default
              hostModule
            ];
          };
          runner = config.config.microvm.runner.qemu;
          run = pkgs.writeShellApplication {
            inherit name;
            runtimeInputs = [
              pkgs.openssh
              pkgs.sshpass
              pkgs.netcat-openbsd
              pkgs.coreutils
              pkgs.e2fsprogs
              pkgs.socat
              pkgs.util-linux
            ];
            text = ''
              set -u
              PASSWORD="coruscant"
              RUN_ROOT="$(${pkgs.coreutils}/bin/mktemp -d "''${TMPDIR:-/tmp}/coruscant-${name}-XXXXXX")"
              RUNNER="${runner}/bin/microvm-run"
              OVERLAY_IMG="$RUN_ROOT/overlay.img"
              QMP_SOCK="$RUN_ROOT/qmp.sock"
              VM_PID=""

              # Fresh writable-store overlay for this instance
              touch "$OVERLAY_IMG"
              chattr +C "$OVERLAY_IMG" >/dev/null 2>&1 || true
              truncate -s 10240M "$OVERLAY_IMG"
              mkfs.ext4 -F -q "$OVERLAY_IMG"

              cleanup() {
                # Graceful guest shutdown via QMP (Ctrl-Alt-Del), then hard kill
                if [ -S "$QMP_SOCK" ]; then
                  (
                    echo '{"execute":"qmp_capabilities"}'
                    echo '{"execute":"input-send-event","arguments":{"events":[{"type":"key","data":{"down":true,"key":{"type":"qcode","data":"ctrl"}}}]}}'
                    echo '{"execute":"input-send-event","arguments":{"events":[{"type":"key","data":{"down":true,"key":{"type":"qcode","data":"alt"}}}]}}'
                    echo '{"execute":"input-send-event","arguments":{"events":[{"type":"key","data":{"down":true,"key":{"type":"qcode","data":"delete"}}}]}}'
                    cat
                  ) | timeout 30 socat STDIO "UNIX:$QMP_SOCK,shut-none" >/dev/null 2>&1 || true
                  for _ in $(seq 1 20); do
                    kill -0 "$VM_PID" 2>/dev/null || break
                    sleep 1
                  done
                fi
                kill "$VM_PID" 2>/dev/null || true
                wait "$VM_PID" 2>/dev/null || true
                rm -rf "$RUN_ROOT" 2>/dev/null || true
              }
              trap cleanup EXIT
              trap 'exit 130' INT
              trap 'exit 143' TERM
              trap 'exit 129' HUP

              # Allocate a free host port in [2222, 5000] while holding an
              # exclusive lock, and keep the lock until QEMU has bound the port.
              # This serializes concurrent launches so two runners never pick the
              # same port (a plain reachability probe would race).
              LOCK_FILE="''${TMPDIR:-/tmp}/coruscant-alloc.lock"
              exec 9>"$LOCK_FILE"
              flock -x 9

              SSH_PORT=2222
              bound=0
              while [ "$SSH_PORT" -le 5000 ]; do
                if nc -z -w1 127.0.0.1 "$SSH_PORT" >/dev/null 2>&1; then
                  SSH_PORT=$((SSH_PORT + 1))
                  continue
                fi
                break
              done
              if [ "$SSH_PORT" -gt 5000 ]; then
                echo "[coruscant] No free port in 2222-5000." >&2
                exit 1
              fi

              # One qemu argv token per line, appended by microvm.extraArgsScript
              ARGS_FILE="$RUN_ROOT/args"
              printf '%s\n' \
                "-netdev" \
                "user,id=net0,hostfwd=tcp:127.0.0.1:''${SSH_PORT}-:22," \
                "-drive" \
                "id=vd0,format=raw,file=''${OVERLAY_IMG},if=none,aio=io_uring,discard=unmap,read-only=off" \
                "-qmp" \
                "unix:''${QMP_SOCK},server,nowait" \
                > "$ARGS_FILE"
              export CORUSCANT_EXTRA_ARGS_FILE="$ARGS_FILE"
              LOG="$RUN_ROOT/boot.log"

              echo "[coruscant] Starting VM headless (SSH port $SSH_PORT, boot logs: $LOG)" >&2
              "$RUNNER" </dev/null >"$LOG" 2>&1 &
              VM_PID=$!

              for _ in $(seq 1 30); do
                if nc -z -w1 127.0.0.1 "$SSH_PORT" >/dev/null 2>&1; then
                  bound=1
                  break
                fi
                if ! kill -0 "$VM_PID" 2>/dev/null; then
                  echo "[coruscant] VM process died during boot. Log:" >&2
                  cat "$LOG" >&2 || true
                  exit 1
                fi
                sleep 1
              done
              flock -u 9
              if [ "$bound" != 1 ]; then
                echo "[coruscant] Port $SSH_PORT not bound after VM start. Log:" >&2
                cat "$LOG" >&2 || true
                exit 1
              fi

              echo "[coruscant] Waiting for SSH on port $SSH_PORT..." >&2
              ready=0
              attempts=180
              while [ "$attempts" -gt 0 ]; do
                attempts=$((attempts - 1))
                if nc -z -w1 127.0.0.1 "$SSH_PORT" 2>/dev/null; then
                  if sshpass -p "$PASSWORD" ssh -p "$SSH_PORT" \
                      -o ConnectTimeout=2 -o StrictHostKeyChecking=no \
                      -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
                      root@127.0.0.1 true 2>/dev/null; then
                    ready=1; break
                  fi
                fi
                sleep 1
              done

              if [ "$ready" != 1 ]; then
                echo "[coruscant] VM unreachable via SSH after 180s. Boot log:" >&2
                cat "$LOG" >&2 || true
                exit 1
              fi

              if [ "$#" -eq 0 ]; then
                echo "[coruscant] Connected. SSH port $SSH_PORT. Type 'exit' to stop the VM..." >&2
                sshpass -p "$PASSWORD" ssh -p "$SSH_PORT" \
                  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                  -o ServerAliveInterval=30 -o LogLevel=ERROR \
                  root@127.0.0.1
              else
                echo "[coruscant] Connected (SSH port $SSH_PORT). Running one-shot command..." >&2
                REMOTE_CMD="$(printf '%q ' "$@")"
                GUEST_CMD="export PATH=/run/current-system/sw/bin:/root/.nix-profile/bin:\$PATH; cd /shared && $REMOTE_CMD"
                echo "[coruscant] In VM: $(printf '%q ' "$@")" >&2
                # Allocate a pty when we are attached to a terminal so tools like
                # `opencode run` can render (and stream) their output; keep the
                # stream raw (no pty) when the output is piped.
                PTY_OPT=""
                [ -t 0 ] && PTY_OPT="-t"
                RCODE=0
                sshpass -p "$PASSWORD" ssh $PTY_OPT -p "$SSH_PORT" \
                  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                  -o LogLevel=ERROR \
                  root@127.0.0.1 "$GUEST_CMD" || RCODE=$?
                echo "[coruscant] Command finished (exit $RCODE). Shutting down the VM..." >&2
                exit "$RCODE"
              fi
            '';
          };
        in {
          nixosConfiguration = config;
          app = {
            type = "app";
            program = "${run}/bin/${name}";
          };
        };

      hosts = {
        reverse = mkHost "run-reverse" ./hosts/reverse;
        research = mkHost "run-research" ./hosts/research;
      };
    in {
      nixosConfigurations = builtins.mapAttrs (_: h: h.nixosConfiguration) hosts;
      apps.${system} = builtins.mapAttrs (_: h: h.app) hosts;
    };
}