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
    # zoetrope fork that reads senpi/omo sessions: live flow graph of an
    # autonomous run (`zoe` in the forensic VM).
    zoetrope = {
      url = "github:Yunor743/zoetrope";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # omo standalone (oh-my-openagent orchestrator binary), vendored from the
    # upstream release - see omo-flake/flake.nix for the packaging notes.
    omo-flake = {
      url = "path:./omo-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs = { self, nixpkgs, microvm, omo-flake, ... } @ inputs :
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # The gateway (nix run .#gateway, also the default app): exposes a remote LLM service on a
      # local key-less port (default 127.0.0.1:11434, the port every VM
      # reaches through host-port-forward-11434), adding the API key itself.
      gateway = pkgs.rustPlatform.buildRustPackage {
        pname = "coruscant-gateway";
        version = "0.1.0";
        src = ./crates/gateway;
        cargoLock.lockFile = ./crates/gateway/Cargo.lock;
        meta = {
          description = "Coruscant gateway: expose a remote LLM service (OpenAI-compatible, Ollama, LiteLLM, OpenRouter) on a local key-less port";
          mainProgram = "gateway";
        };
      };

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
          # The 9p project share is read/write on research, read-only on reverse.
          hostSharedReadOnly = if name == "run-reverse" then "true" else "false";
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

              # Optional resource overrides: --cpu=N and --ram=N (MB, or Ng).
              # When omitted, fall back to the defaults baked into the image
              # (4 CPUs / 8192 MB RAM). Flags are consumed and removed from
              # the command forwarded to the guest.
              CPU_SPEC=""
              RAM_SPEC=""
              # --model=NAME: model to use on the host's model server
              # (localhost:11434 in the guest), handed to the guest through
              # /run/coruscant/model once SSH is up (consumed by forensic's
              # dfir-autonomous).
              MODEL_SPEC=""
              # --api-key=KEY (or CORUSCANT_API_KEY, which keeps it out of shell
              # history and ps): key for that model server, piped to the guest
              # over ssh stdin into /run/coruscant/api-key, never printed.
              API_KEY_SPEC="''${CORUSCANT_API_KEY:-}"
              # --host-port=N: host port the guest reaches as localhost:11434
              # (default 11434), e.g. a gateway listening elsewhere. Written to
              # /run/coruscant/host-port once SSH is up; the guest relay
              # (host-port-forward-11434) is then restarted to pick it up.
              HOST_PORT_SPEC=""
              # --profile=local|remote: how forensic's dfir-autonomous sizes
              # omo. local (default) = one sequential analyst, bounded for a
              # small model on a single GPU; remote = omo's full orchestration
              # for a strong hosted model. Written to /run/coruscant/profile.
              PROFILE_SPEC=""
              REST=()
              while [ "$#" -gt 0 ]; do
                case "$1" in
                  --cpu=*)
                    CPU_SPEC="''${1#--cpu=}"; shift ;;
                  --ram=*)
                    RAM_SPEC="''${1#--ram=}"; shift ;;
                  --cpu)
                    if [ "$#" -lt 2 ]; then echo "[coruscant] --cpu missing value" >&2; exit 1; fi
                    CPU_SPEC="$2"; shift 2 ;;
                  --ram)
                    if [ "$#" -lt 2 ]; then echo "[coruscant] --ram missing value" >&2; exit 1; fi
                    RAM_SPEC="$2"; shift 2 ;;
                  --model=*)
                    MODEL_SPEC="''${1#--model=}"; shift ;;
                  --model)
                    if [ "$#" -lt 2 ]; then echo "[coruscant] --model missing value" >&2; exit 1; fi
                    MODEL_SPEC="$2"; shift 2 ;;
                  --api-key=*)
                    API_KEY_SPEC="''${1#--api-key=}"; shift ;;
                  --api-key)
                    if [ "$#" -lt 2 ]; then echo "[coruscant] --api-key missing value" >&2; exit 1; fi
                    API_KEY_SPEC="$2"; shift 2 ;;
                  --profile=*)
                    PROFILE_SPEC="''${1#--profile=}"; shift ;;
                  --profile)
                    if [ "$#" -lt 2 ]; then echo "[coruscant] --profile missing value" >&2; exit 1; fi
                    PROFILE_SPEC="$2"; shift 2 ;;
                  --host-port=*)
                    HOST_PORT_SPEC="''${1#--host-port=}"; shift ;;
                  --host-port)
                    if [ "$#" -lt 2 ]; then echo "[coruscant] --host-port missing value" >&2; exit 1; fi
                    HOST_PORT_SPEC="$2"; shift 2 ;;
                  *)
                    REST+=("$1"); shift ;;
                esac
              done
              set -- "''${REST[@]}"

              if [ -n "$PROFILE_SPEC" ] && [ "$PROFILE_SPEC" != local ] && [ "$PROFILE_SPEC" != remote ]; then
                echo "[coruscant] Invalid --profile: '$PROFILE_SPEC' (expect local or remote)" >&2
                exit 1
              fi
              if [ -n "$HOST_PORT_SPEC" ]; then
                if ! [[ "$HOST_PORT_SPEC" =~ ^[0-9]{1,5}$ ]] || [ "$((10#$HOST_PORT_SPEC))" -lt 1 ] || [ "$((10#$HOST_PORT_SPEC))" -gt 65535 ]; then
                  echo "[coruscant] Invalid --host-port: '$HOST_PORT_SPEC' (expect a port in [1,65535])" >&2
                  exit 1
                fi
                HOST_PORT_SPEC="$((10#$HOST_PORT_SPEC))"
              fi

              CPU_N=4
              RAM_MB=8192
              if [ -n "$CPU_SPEC" ]; then
                if ! [[ "$CPU_SPEC" =~ ^[0-9]+$ ]]; then
                  echo "[coruscant] Invalid --cpu: '$CPU_SPEC' (expect integer)" >&2
                  exit 1
                fi
                CPU_N=$((CPU_SPEC))
                if [ "$CPU_N" -lt 1 ] || [ "$CPU_N" -gt 64 ]; then
                  echo "[coruscant] --cpu out of range [1,64]: $CPU_N" >&2
                  exit 1
                fi
              fi
              if [ -n "$RAM_SPEC" ]; then
                RAW="$RAM_SPEC"
                case "$RAW" in
                  *[gG]) RAW="''${RAW%[gG]}"; RAW=$((RAW * 1024)) ;;
                  *[mM]) RAW="''${RAW%[mM]}" ;;
                esac
                if ! [[ "$RAW" =~ ^[0-9]+$ ]]; then
                  echo "[coruscant] Invalid --ram: '$RAM_SPEC' (expect MB or Ng)" >&2
                  exit 1
                fi
                RAM_MB=$((RAW))
                if [ "$RAM_MB" -lt 512 ]; then
                  echo "[coruscant] --ram too low (min 512 MB): $RAM_MB" >&2
                  exit 1
                fi
                if [ "$RAM_MB" -lt 4096 ]; then
                  echo "[coruscant] WARNING: --ram=$RAM_MB MB is below the ~4 GB this guest needs to boot reliably (docker/herdr/nodejs/opencode + erofs store). Expect OOM or boot/store failures." >&2
                fi
              fi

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
                    # Keep the QMP connection open briefly for the reply, then
                    # exit: a bare `cat` here blocks on stdin forever when the
                    # runner is not attached to a terminal (one-shot / CI),
                    # hanging every run after "Shutting down the VM".
                    sleep 2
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
                "-fsdev" \
                "local,id=fs1,path=.,security_model=none,readonly=${hostSharedReadOnly}" \
                "-device" \
                "virtio-9p-device,fsdev=fs1,mount_tag=host-shared" \
                "-m" \
                "''${RAM_MB}M" \
                "-smp" \
                "''${CPU_N}" \
                > "$ARGS_FILE"

              export CORUSCANT_EXTRA_ARGS_FILE="$ARGS_FILE"
              LOG="$RUN_ROOT/boot.log"

              echo "[coruscant] Starting VM headless (SSH port $SSH_PORT, ''${CPU_N} CPU / ''${RAM_MB} MB RAM, boot logs: $LOG)" >&2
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

              # A file (not an env var) so the choice reaches both the
              # one-shot command and the interactive login; /run is a tmpfs.
              if [ -n "$MODEL_SPEC" ]; then
                sshpass -p "$PASSWORD" ssh -p "$SSH_PORT" \
                  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                  -o LogLevel=ERROR \
                  root@127.0.0.1 "mkdir -p /run/coruscant && printf %s $(printf '%q' "$MODEL_SPEC") > /run/coruscant/model"
                echo "[coruscant] model: $MODEL_SPEC" >&2
              fi
              if [ -n "$PROFILE_SPEC" ]; then
                sshpass -p "$PASSWORD" ssh -p "$SSH_PORT" \
                  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                  -o LogLevel=ERROR \
                  root@127.0.0.1 "mkdir -p /run/coruscant && printf %s $PROFILE_SPEC > /run/coruscant/profile"
                echo "[coruscant] profile: $PROFILE_SPEC" >&2
              fi
              if [ -n "$HOST_PORT_SPEC" ]; then
                sshpass -p "$PASSWORD" ssh -p "$SSH_PORT" \
                  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                  -o LogLevel=ERROR \
                  root@127.0.0.1 "mkdir -p /run/coruscant && printf %s $HOST_PORT_SPEC > /run/coruscant/host-port && systemctl restart host-port-forward-11434"
                echo "[coruscant] guest localhost:11434 -> host port $HOST_PORT_SPEC" >&2
              fi
              if [ -n "$API_KEY_SPEC" ]; then
                printf %s "$API_KEY_SPEC" | sshpass -p "$PASSWORD" ssh -p "$SSH_PORT" \
                  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                  -o LogLevel=ERROR \
                  root@127.0.0.1 "mkdir -p /run/coruscant && umask 077 && cat > /run/coruscant/api-key"
                echo "[coruscant] api key injected (/run/coruscant/api-key)" >&2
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
        # forensic: DFIR analyst VM, project dir shared read-write (the
        # autonomous analyst reads artifacts from and writes its typst
        # report to /shared).
        forensic = mkHost "run-forensic" ./hosts/forensic;
      };
    in {
      nixosConfigurations = builtins.mapAttrs (_: h: h.nixosConfiguration) hosts;
      packages.${system} = { inherit gateway; };
      apps.${system} = (builtins.mapAttrs (_: h: h.app) hosts) // {
        gateway = {
          type = "app";
          program = "${gateway}/bin/gateway";
        };
        # Default app: the gateway (nix run .#), not a VM host.
        default = {
          type = "app";
          program = "${gateway}/bin/gateway";
        };
      };
    };
}